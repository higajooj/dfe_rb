require "openssl"
require "time"

module DfeRb
  # Offline ICP-Brasil certificate trust check for XML document signers.
  #
  # Verifies that an end-entity X.509 certificate chains to an ICP-Brasil root CA
  # through the bundled intermediate ACs at a given signing time (`at:`), honors
  # basicConstraints and keyUsage, and (when `tax_id:` is given) names the expected
  # CNPJ root (first 8 characters) or exact CPF from subjectAltName otherName
  # 2.16.76.1.3.3 / 2.16.76.1.3.1 (falling back to the CN).
  #
  # Performs NO network access (no AIA fetching, no CRL or OCSP revocation checks).
  # Revocation is not checked here: callers that need live authorization or status
  # confirmation should consult SEFAZ / Sefin Nacional directly.
  module Signer
    PEM_CERT = /-----BEGIN CERTIFICATE-----.+?-----END CERTIFICATE-----/m
    UNKNOWN_ISSUER_ERRORS = [
      OpenSSL::X509::V_ERR_UNABLE_TO_GET_ISSUER_CERT,
      OpenSSL::X509::V_ERR_UNABLE_TO_GET_ISSUER_CERT_LOCALLY
    ].freeze
    TIME_ERRORS = [
      OpenSSL::X509::V_ERR_CERT_NOT_YET_VALID,
      OpenSSL::X509::V_ERR_CERT_HAS_EXPIRED
    ].freeze
    MAX_CHAIN_DEPTH = 10

    # Outcome of checking a signer certificate.
    #
    # `status` is one of:
    # - :trusted           chains to ICP-Brasil, valid at `checked_at`, matches `tax_id` (if given)
    # - :untrusted         outside ICP-Brasil (self-signed, CA/keyUsage violation, forged chain, or non-ICP issuer)
    # - :unknown_issuer    issuer looks like ICP-Brasil (or custom trust), not in the bundled intermediates
    # - :not_valid_at_time certificate (or its chain) was not valid at `checked_at`
    # - :tax_id_mismatch   signer CNPJ root / CPF does not match the expected `tax_id`
    Result = Data.define(:status, :certificate, :tax_id, :cnpj, :cpf, :subject, :issuer, :not_before, :not_after, :checked_at, :reason, :chain) do
      def trusted? = status == :trusted

      def untrusted? = status == :untrusted

      def unknown_issuer? = status == :unknown_issuer

      def not_valid_at_time? = status == :not_valid_at_time

      def tax_id_mismatch? = status == :tax_id_mismatch

      def cnpj_root = cnpj&.slice(0, 8)
    end

    class << self
      def roots
        @roots ||= load_bundle(DfeRb::SIGNER_ROOTS_BUNDLE).freeze
      end

      def intermediates
        @intermediates ||= load_bundle(DfeRb::SIGNER_INTERMEDIATES_BUNDLE).freeze
      end

      # Dedicated trust store for document signers (never shares DfeRb.cert_store,
      # and never loads OS default roots).
      def trust_store
        @trust_store ||= build_store(roots)
      end

      def no_time_trust_store
        @no_time_trust_store ||= build_store(roots, check_time: false)
      end

      def intermediate_index
        @intermediate_index ||= index_by_subject(intermediates)
      end

      def known_subjects
        @known_subjects ||= (roots + intermediates).map { |c| c.subject.to_der }.to_set.freeze
      end

      # Clears memoized trust bundles (useful in tests that stub bundle paths).
      def reset!
        @roots = nil
        @intermediates = nil
        @trust_store = nil
        @no_time_trust_store = nil
        @intermediate_index = nil
        @known_subjects = nil
      end

      # Verifies `certificate` (an OpenSSL::X509::Certificate or DfeRb::Certificate) at `at`.
      #
      #   result = DfeRb::Signer.verify(cert, at: dh_emi, tax_id: emitter_cnpj)
      #   result.trusted? # => true
      def verify(certificate, at: Time.now, tax_id: nil, store: nil, roots: nil, intermediates: nil)
        cert = unwrap_certificate(certificate)
        checked_at = coerce_time(at)
        return build_result(:untrusted, nil, checked_at, reason: "missing signer certificate") unless cert

        if Certificate.malformed_identity?(cert)
          return build_result(:untrusted, cert, checked_at, reason: "malformed ICP-Brasil certificate identity")
        end

        if ca_certificate?(cert)
          return build_result(:untrusted, cert, checked_at, reason: "signer certificate is a CA certificate")
        end

        if (ku_reason = key_usage_problem(cert))
          return build_result(:untrusted, cert, checked_at, reason: ku_reason)
        end

        if cert.subject == cert.issuer
          return build_result(:untrusted, cert, checked_at, reason: "signer certificate is self-signed")
        end

        custom_trust = !store.nil? || !roots.nil?
        active_store, no_time_store, active_index, active_subjects = resolve_trust(store, roots, intermediates, custom_trust)
        candidate_chain = collect_chain(cert, active_index)

        ctx = OpenSSL::X509::StoreContext.new(active_store, cert, candidate_chain)
        ctx.time = checked_at
        if ctx.verify
          return check_tax_id(cert, checked_at, tax_id, chain: ctx.chain.freeze)
        end

        classify_failure(cert, checked_at, tax_id, ctx, no_time_store, candidate_chain, active_subjects, custom_trust)
      end

      private

      def load_bundle(path)
        File.read(path).scan(PEM_CERT).map { |pem| OpenSSL::X509::Certificate.new(pem) }
      end

      def build_store(certs, check_time: true)
        OpenSSL::X509::Store.new.tap do |store|
          store.flags = OpenSSL::X509::V_FLAG_NO_CHECK_TIME unless check_time
          certs.each { |cert| store.add_cert(cert) }
        end
      end

      def index_by_subject(certs)
        index = Hash.new { |hash, key| hash[key] = [] }
        certs.each { |cert| index[cert.subject.to_der] << cert }
        index.transform_values(&:freeze).freeze
      end

      def unwrap_certificate(certificate)
        return nil if certificate.nil?
        return certificate.certificate if certificate.is_a?(DfeRb::Certificate)
        return certificate if certificate.is_a?(OpenSSL::X509::Certificate)

        raise ArgumentError, "expected an OpenSSL::X509::Certificate or DfeRb::Certificate, got #{certificate.class}"
      end

      def coerce_time(at)
        case at
        when Time then at
        when String then Time.iso8601(at)
        when Date then at.to_time
        else
          raise ArgumentError, "expected Time, Date or ISO-8601 String for at:, got #{at.class}"
        end
      end

      def resolve_trust(store, custom_roots, custom_intermediates, custom_trust)
        if custom_trust
          root_list = Array(custom_roots)
          active_store = store || build_store(root_list)
          no_time_store = if custom_roots
            build_store(root_list, check_time: false)
          else
            # Cannot clone an opaque Store safely; fall back to time check on the leaf when store: alone is given.
            nil
          end
          inter_list = Array(custom_intermediates)
          active_index = index_by_subject(inter_list)
          active_subjects = (root_list + inter_list).map { |c| c.subject.to_der }.to_set
          [active_store, no_time_store, active_index, active_subjects]
        elsif custom_intermediates
          inter_list = Array(custom_intermediates)
          active_index = index_by_subject(inter_list)
          active_subjects = (roots + inter_list).map { |c| c.subject.to_der }.to_set
          [trust_store, no_time_trust_store, active_index, active_subjects]
        else
          [trust_store, no_time_trust_store, intermediate_index, known_subjects]
        end
      end

      def collect_chain(leaf, index)
        chain = []
        seen = Set.new([leaf.to_der])
        frontier = [leaf.issuer.to_der]
        depth = 0

        while !frontier.empty? && depth < MAX_CHAIN_DEPTH
          next_frontier = []
          frontier.each do |issuer_der|
            (index[issuer_der] || []).each do |candidate|
              der = candidate.to_der
              next if seen.include?(der)

              seen << der
              chain << candidate
              next_frontier << candidate.issuer.to_der unless candidate.subject == candidate.issuer
            end
          end
          frontier = next_frontier
          depth += 1
        end
        chain
      end

      def ca_certificate?(cert)
        bc = cert.extensions.find { |ext| ext.oid == "basicConstraints" }
        !!bc&.value&.include?("CA:TRUE")
      end

      def key_usage_problem(cert)
        ku = cert.extensions.find { |ext| ext.oid == "keyUsage" }
        # An omitted keyUsage places no restriction on a historical leaf.
        return nil unless ku

        usages = ku.value.split(",").map(&:strip)
        return nil if usages.include?("Digital Signature")

        "signer certificate keyUsage (#{ku.value}) does not allow digital signatures"
      end

      def icp_brasil_issuer?(cert)
        attrs = cert.issuer.to_a
        attrs.any? { |oid, value, _| oid == "O" && value == "ICP-Brasil" } &&
          attrs.any? { |oid, value, _| oid == "C" && value == "BR" }
      end

      def classify_failure(cert, checked_at, tax_id, ctx, no_time_store, candidate_chain, active_subjects, custom_trust)
        error = ctx.error
        error_string = ctx.error_string

        if TIME_ERRORS.include?(error)
          if no_time_store
            no_time_ctx = OpenSSL::X509::StoreContext.new(no_time_store, cert, candidate_chain)
            if no_time_ctx.verify
              return build_result(:not_valid_at_time, cert, checked_at, reason: time_failure_reason(cert, checked_at, error_string))
            end

            error = no_time_ctx.error
            error_string = no_time_ctx.error_string
          else
            return build_result(:not_valid_at_time, cert, checked_at, reason: time_failure_reason(cert, checked_at, error_string))
          end
        end

        if UNKNOWN_ISSUER_ERRORS.include?(error)
          # If our bundle has a CA with this issuer's Subject DN, yet verification failed,
          # it did not actually sign this certificate (forged issuer or key mismatch).
          if active_subjects.include?(cert.issuer.to_der)
            return build_result(:untrusted, cert, checked_at, reason: "issuer in trust bundle did not sign this certificate (#{error_string})")
          end

          # Outside ICP-Brasil altogether (when verifying against the default ICP-Brasil bundle).
          if !custom_trust && !icp_brasil_issuer?(cert)
            return build_result(:untrusted, cert, checked_at, reason: "issuer is outside ICP-Brasil (#{cert.issuer})")
          end

          # Even when the intermediate is missing, reject a certificate invalid at the signed date
          # or naming another CNPJ root / CPF.
          if checked_at < cert.not_before || checked_at > cert.not_after
            return build_result(:not_valid_at_time, cert, checked_at, reason: time_failure_reason(cert, checked_at, "certificate outside validity window"))
          end

          if tax_id && (mismatch = tax_id_mismatch_result(cert, checked_at, tax_id))
            return mismatch
          end

          return build_result(:unknown_issuer, cert, checked_at, reason: "intermediate issuer not in trust bundle (#{cert.issuer})")
        end

        build_result(:untrusted, cert, checked_at, reason: error_string)
      end

      def time_failure_reason(cert, checked_at, fallback)
        if checked_at < cert.not_before
          "signer certificate was not yet valid at #{checked_at.iso8601} (valid from #{cert.not_before.utc.iso8601})"
        elsif checked_at > cert.not_after
          "signer certificate expired before #{checked_at.iso8601} (expired at #{cert.not_after.utc.iso8601})"
        else
          "certificate chain was not valid at #{checked_at.iso8601} (#{fallback})"
        end
      end

      def check_tax_id(cert, checked_at, tax_id, chain:)
        if tax_id
          mismatch = tax_id_mismatch_result(cert, checked_at, tax_id, chain: chain)
          return mismatch if mismatch
        end

        build_result(:trusted, cert, checked_at, chain: chain)
      end

      def tax_id_mismatch_result(cert, checked_at, expected_raw, chain: nil)
        expected = DfeRb::TaxId.normalize(expected_raw)
        cnpj = DfeRb::Certificate.cnpj_of(cert)
        cpf = DfeRb::Certificate.cpf_of(cert)

        case expected.length
        when 14
          return nil if cnpj && cnpj[0, 8] == expected[0, 8]

          reason = cnpj ? "signer CNPJ root #{cnpj[0, 8]} does not match expected #{expected[0, 8]}" : "signer certificate carries no CNPJ matching #{expected[0, 8]}"
          build_result(:tax_id_mismatch, cert, checked_at, reason: reason, chain: chain)
        when 11
          return nil if cpf && cpf == expected

          reason = cpf ? "signer CPF #{cpf} does not match expected #{expected}" : "signer certificate carries no CPF matching #{expected}"
          build_result(:tax_id_mismatch, cert, checked_at, reason: reason, chain: chain)
        else
          raise ArgumentError, "expected a 14-character CNPJ or 11-digit CPF for tax_id:, got #{expected_raw.inspect}"
        end
      end

      def build_result(status, cert, checked_at, reason: nil, chain: nil)
        cnpj = cert && DfeRb::Certificate.cnpj_of(cert)
        cpf = cert && DfeRb::Certificate.cpf_of(cert)
        Result.new(
          status: status,
          certificate: cert,
          tax_id: cnpj || cpf,
          cnpj: cnpj,
          cpf: cpf,
          subject: cert&.subject&.to_s,
          issuer: cert&.issuer&.to_s,
          not_before: cert&.not_before,
          not_after: cert&.not_after,
          checked_at: checked_at,
          reason: reason,
          chain: chain
        )
      end
    end
  end
end

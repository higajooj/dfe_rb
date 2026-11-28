require "spec_helper"

RSpec.describe DfeRb::Signer do
  def build_cert(subject:, key:, issuer: nil, issuer_key: nil, ca: false, key_usage: nil, san: nil,
    not_before: Time.utc(2020, 1, 1), not_after: Time.utc(2030, 1, 1))
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = rand(1..10**12)
    cert.subject = OpenSSL::X509::Name.parse(subject)
    cert.issuer = issuer ? issuer.subject : cert.subject
    cert.public_key = key.public_key
    cert.not_before = not_before
    cert.not_after = not_after
    factory = OpenSSL::X509::ExtensionFactory.new(issuer || cert, cert)
    cert.add_extension(factory.create_extension("basicConstraints", ca ? "CA:TRUE" : "CA:FALSE", true))
    ku = key_usage || (ca ? "keyCertSign,cRLSign" : "digitalSignature,nonRepudiation")
    cert.add_extension(factory.create_extension("keyUsage", ku, true)) unless ku == :none
    cert.add_extension(factory.create_extension("subjectAltName", san, false)) if san
    cert.sign(issuer_key || key, "SHA256")
    cert
  end

  let(:root_key) { OpenSSL::PKey::RSA.new(2048) }
  let(:root_cert) do
    build_cert(subject: "/C=BR/O=ICP-Brasil/OU=ITI/CN=Test Root v5", key: root_key, ca: true,
      not_before: Time.utc(2015, 1, 1), not_after: Time.utc(2035, 1, 1))
  end

  let(:inter_key) { OpenSSL::PKey::RSA.new(2048) }
  let(:inter_cert) do
    build_cert(subject: "/C=BR/O=ICP-Brasil/OU=RFB/CN=AC Teste RFB v5", key: inter_key,
      issuer: root_cert, issuer_key: root_key, ca: true,
      not_before: Time.utc(2018, 1, 1), not_after: Time.utc(2032, 1, 1))
  end

  let(:leaf_key) { OpenSSL::PKey::RSA.new(2048) }
  let(:leaf_cert) do
    build_cert(subject: "/C=BR/O=ICP-Brasil/CN=EMPRESA TESTE LTDA:11444777000161", key: leaf_key,
      issuer: inter_cert, issuer_key: inter_key,
      san: "otherName:2.16.76.1.3.3;UTF8:11444777000161",
      not_before: Time.utc(2024, 1, 1), not_after: Time.utc(2025, 1, 1))
  end

  describe "bundled ICP-Brasil signer store" do
    it "keeps signer trust anchors separate from the TLS CA_BUNDLE" do
      tls_roots = File.read(DfeRb::CA_BUNDLE).scan(described_class::PEM_CERT).map { |p| OpenSSL::X509::Certificate.new(p) }
      expect(tls_roots.size).to eq(4)
      expect(described_class.roots.size).to be > tls_roots.size
      expect(described_class.roots.map { |c| c.subject.to_a.assoc("CN")[1] }).to include(
        "Autoridade Certificadora Raiz Brasileira v2",
        "Autoridade Certificadora Raiz Brasileira v5",
        "Autoridade Certificadora Raiz Brasileira v10",
        "Autoridade Certificadora Raiz Brasileira v11",
        "Autoridade Certificadora Raiz Brasileira v12"
      )
      expect(described_class.roots.map { |c| c.subject.to_a.assoc("CN")[1] }).not_to include(
        "Autoridade Certificadora Raiz Brasileira v3"
      )
      expect(described_class.intermediates.size).to be > 100
      expect(described_class.trust_store).to be(described_class.trust_store)
    end

    it "rejects a certificate issued by a non-ICP-Brasil CA as untrusted (not unknown_issuer)" do
      foreign_ca_key = OpenSSL::PKey::RSA.new(2048)
      foreign_ca = build_cert(subject: "/C=US/O=Foreign CA/CN=Foreign Root", key: foreign_ca_key, ca: true)
      foreign_leaf = build_cert(subject: "/CN=ATTACKER:11444777000161", key: leaf_key,
        issuer: foreign_ca, issuer_key: foreign_ca_key)

      result = described_class.verify(foreign_leaf, at: Time.utc(2024, 6, 1), tax_id: "11444777000161")
      expect(result).to be_untrusted
      expect(result.reason).to include("outside ICP-Brasil")
    end

    it "classifies an unbundled ICP-Brasil intermediate as unknown_issuer" do
      missing_ac_key = OpenSSL::PKey::RSA.new(2048)
      missing_ac = build_cert(subject: "/C=BR/O=ICP-Brasil/CN=AC Nova Ainda Nao Empacotada v99", key: missing_ac_key, ca: true)
      leaf = build_cert(subject: "/CN=EMPRESA:11444777000161", key: leaf_key,
        issuer: missing_ac, issuer_key: missing_ac_key,
        san: "otherName:2.16.76.1.3.3;UTF8:11444777000161")

      result = described_class.verify(leaf, at: Time.utc(2024, 6, 1), tax_id: "11444777000161")
      expect(result).to be_unknown_issuer
      expect(result.cnpj).to eq("11444777000161")
    end

    it "still refuses an unbundled ICP-Brasil intermediate when the leaf is expired or names another CNPJ" do
      missing_ac_key = OpenSSL::PKey::RSA.new(2048)
      missing_ac = build_cert(subject: "/C=BR/O=ICP-Brasil/CN=AC Nova v99", key: missing_ac_key, ca: true)
      leaf = build_cert(subject: "/CN=EMPRESA:11444777000161", key: leaf_key,
        issuer: missing_ac, issuer_key: missing_ac_key,
        san: "otherName:2.16.76.1.3.3;UTF8:11444777000161",
        not_before: Time.utc(2022, 1, 1), not_after: Time.utc(2023, 1, 1))

      expired = described_class.verify(leaf, at: Time.utc(2024, 6, 1), tax_id: "11444777000161")
      expect(expired).to be_not_valid_at_time

      wrong_cnpj = described_class.verify(leaf, at: Time.utc(2022, 6, 1), tax_id: "99888777000100")
      expect(wrong_cnpj).to be_tax_id_mismatch
    end
  end

  describe ".verify with a test CA hierarchy" do
    let(:trust) { {roots: [root_cert], intermediates: [inter_cert]} }

    it "trusts a valid chain at the signing time, including a certificate expired since" do
      result = described_class.verify(leaf_cert, at: Time.utc(2024, 6, 15, 12, 0, 0), tax_id: "11444777000242", **trust)

      expect(result).to be_trusted
      expect(result.cnpj).to eq("11444777000161")
      expect(result.cnpj_root).to eq("11444777")
      expect(result.tax_id).to eq("11444777000161")
      expect(result.chain.size).to eq(3)
    end

    it "accepts an ISO-8601 time string and a DfeRb::Certificate wrapper" do
      wrapped = DfeRb::Certificate.new(certificate: leaf_cert, private_key: leaf_key)
      result = described_class.verify(wrapped, at: "2024-06-15T12:00:00-03:00", tax_id: "11.444.777/0001-61", **trust)

      expect(result).to be_trusted
    end

    it "refuses a malformed SAN identity even when the CN names the emitter" do
      leaf = build_cert(subject: "/CN=EMPRESA:11444777000161", key: leaf_key, issuer: inter_cert, issuer_key: inter_key,
        san: "otherName:2.16.76.1.3.3;UTF8:invalid")
      expect(described_class.verify(leaf, at: Time.utc(2025, 1, 1), tax_id: "11444777000161", **trust)).to be_untrusted
    end

    it "checks time validity for the root and intermediate at the issue date" do
      at = Time.utc(2025, 1, 1)
      [true, false].each do |expired_root|
        root = build_cert(subject: "/C=BR/O=ICP-Brasil/CN=Root", key: root_key, ca: true,
          not_after: Time.utc(expired_root ? 2024 : 2030, 1, 1))
        intermediate = build_cert(subject: "/C=BR/O=ICP-Brasil/CN=Intermediate", key: inter_key, issuer: root, issuer_key: root_key,
          ca: true, not_after: Time.utc(expired_root ? 2030 : 2024, 1, 1))
        leaf = build_cert(subject: "/CN=EMPRESA:11444777000161", key: leaf_key, issuer: intermediate, issuer_key: inter_key)
        expect(described_class.verify(leaf, at:, roots: [root], intermediates: [intermediate])).to be_not_valid_at_time
      end
    end

    it "accepts an alphanumeric CNPJ and reads CPF from SAN or CN fallback" do
      alpha_leaf = build_cert(subject: "/CN=EMPRESA NOVA", key: leaf_key, issuer: inter_cert, issuer_key: inter_key,
        san: "otherName:2.16.76.1.3.3;UTF8:12ABC34501DE35")
      expect(described_class.verify(alpha_leaf, at: Time.utc(2025, 1, 1), tax_id: "12ABC345000299", **trust)).to be_trusted

      cpf_san_leaf = build_cert(subject: "/CN=PRODUTOR RURAL", key: leaf_key, issuer: inter_cert, issuer_key: inter_key,
        san: "otherName:2.16.76.1.3.1;UTF8:0101198052998224725000000000000000000000000")
      cpf_result = described_class.verify(cpf_san_leaf, at: Time.utc(2025, 1, 1), tax_id: "52998224725", **trust)
      expect(cpf_result).to be_trusted
      expect(cpf_result.cpf).to eq("52998224725")

      cpf_cn_leaf = build_cert(subject: "/CN=PRODUTOR RURAL:52998224725", key: leaf_key, issuer: inter_cert, issuer_key: inter_key)
      expect(described_class.verify(cpf_cn_leaf, at: Time.utc(2025, 1, 1), tax_id: "52998224725", **trust)).to be_trusted
      expect(described_class.verify(cpf_cn_leaf, at: Time.utc(2025, 1, 1), tax_id: "11122233344", **trust)).to be_tax_id_mismatch
    end

    it "refuses a certificate whose CNPJ root differs from the expected emitter" do
      result = described_class.verify(leaf_cert, at: Time.utc(2024, 6, 15), tax_id: "99888777000100", **trust)

      expect(result).to be_tax_id_mismatch
      expect(result.reason).to include("11444777")
      expect(result.reason).to include("99888777")
    end

    it "refuses a certificate that was expired or not yet valid at the checked time" do
      before = described_class.verify(leaf_cert, at: Time.utc(2023, 12, 31), tax_id: "11444777000161", **trust)
      after = described_class.verify(leaf_cert, at: Time.utc(2025, 1, 2), tax_id: "11444777000161", **trust)

      expect(before).to be_not_valid_at_time
      expect(before.reason).to include("not yet valid")
      expect(after).to be_not_valid_at_time
      expect(after.reason).to include("expired")
    end

    it "refuses a self-signed certificate as untrusted even if also expired" do
      self_signed = build_cert(subject: "/CN=FORGED:11444777000161", key: leaf_key,
        not_before: Time.utc(2020, 1, 1), not_after: Time.utc(2021, 1, 1))

      result = described_class.verify(self_signed, at: Time.utc(2024, 6, 1), tax_id: "11444777000161", **trust)
      expect(result).to be_untrusted
      expect(result.reason).to include("self-signed")
    end

    it "refuses a certificate claiming an issuer in the bundle that did not sign it" do
      attacker_key = OpenSSL::PKey::RSA.new(2048)
      forged = build_cert(subject: "/CN=FORGED:11444777000161", key: leaf_key,
        issuer: inter_cert, issuer_key: attacker_key,
        not_before: Time.utc(2024, 1, 1), not_after: Time.utc(2025, 1, 1))

      result = described_class.verify(forged, at: Time.utc(2024, 6, 1), tax_id: "11444777000161", **trust)
      expect(result).to be_untrusted
    end

    it "refuses a CA certificate used as a leaf and a leaf without digitalSignature keyUsage" do
      ca_leaf = build_cert(subject: "/CN=SUB CA:11444777000161", key: leaf_key,
        issuer: inter_cert, issuer_key: inter_key, ca: true)
      expect(described_class.verify(ca_leaf, at: Time.utc(2024, 6, 1), **trust)).to be_untrusted

      enc_only = build_cert(subject: "/CN=ENC ONLY:11444777000161", key: leaf_key,
        issuer: inter_cert, issuer_key: inter_key, key_usage: "keyEncipherment")
      expect(described_class.verify(enc_only, at: Time.utc(2024, 6, 1), **trust)).to be_untrusted
    end

    it "enforces basicConstraints and keyUsage on intermediate CAs" do
      non_ca_inter_key = OpenSSL::PKey::RSA.new(2048)
      non_ca_inter = build_cert(subject: "/C=BR/O=ICP-Brasil/CN=Fake Inter", key: non_ca_inter_key,
        issuer: root_cert, issuer_key: root_key, ca: false, key_usage: "digitalSignature")
      leaf = build_cert(subject: "/CN=LEAF:11444777000161", key: leaf_key,
        issuer: non_ca_inter, issuer_key: non_ca_inter_key)

      result = described_class.verify(leaf, at: Time.utc(2024, 6, 1), roots: [root_cert], intermediates: [non_ca_inter])
      expect(result).to be_untrusted
    end

    it "returns unknown_issuer when the intermediate is omitted from the bundle" do
      result = described_class.verify(leaf_cert, at: Time.utc(2024, 6, 15), tax_id: "11444777000161",
        roots: [root_cert], intermediates: [])
      expect(result).to be_unknown_issuer
    end
  end

  describe "DfeRb::Signature.signer and DfeRb::Nfse::Note#signer" do
    let(:trust) { {roots: [root_cert], intermediates: [inter_cert]} }
    let(:wrapped) { DfeRb::Certificate.new(certificate: leaf_cert, private_key: leaf_key) }

    it "checks the signer of a signed XML and distinguishes valid XML signature from trusted signer" do
      ns = "http://www.portalfiscal.inf.br/nfe"
      unsigned = %(<NFe xmlns="#{ns}"><infNFe Id="NFe1"><ide><dhEmi>2024-06-15T10:00:00-03:00</dhEmi></ide></infNFe></NFe>)
      signed_trusted = DfeRb::Nfe::Signature.sign_nfe(unsigned, wrapped)

      expect(DfeRb::Nfe::Signature.verify(signed_trusted)).to be(true)
      expect(DfeRb::Nfe::Signature.signer(signed_trusted, at: "2024-06-15T10:00:00-03:00", tax_id: "11444777000161", **trust)).to be_trusted

      self_signed_cert = DfeRb::Certificate.from_pkcs12(pkcs12_der(cnpj: "11444777000161"), "cert-pass")
      signed_untrusted = DfeRb::Nfe::Signature.sign_nfe(unsigned, self_signed_cert)
      expect(DfeRb::Nfe::Signature.verify(signed_untrusted)).to be(true)
      expect(DfeRb::Nfe::Signature.signer(signed_untrusted, at: "2024-06-15T10:00:00-03:00", tax_id: "11444777000161", **trust)).to be_untrusted
    end

    it "checks the outer signature of an NFS-e via Note#signer" do
      client = nfse_client
      signed_dps = client.sign(service_declaration(client))
      outer = DfeRb::Signature.sign(nfse_xml(signed_dps.xml), wrapped,
        namespace: DfeRb::Nfse::NAMESPACE, container: "NFSe", signed: "infNFSe", digest: :sha256)
      note = DfeRb::Nfse::Note.new(outer)

      expect(note).to be_signed
      expect(note.signer(at: Time.utc(2024, 6, 15), **trust)).to be_trusted
      expect(note.signer(at: Time.utc(2024, 6, 15))).to be_unknown_issuer

      self_signed_cert = DfeRb::Certificate.from_pkcs12(pkcs12_der(cnpj: "05621288000140"), "cert-pass")
      forged = DfeRb::Signature.sign(nfse_xml(signed_dps.xml), self_signed_cert,
        namespace: DfeRb::Nfse::NAMESPACE, container: "NFSe", signed: "infNFSe", digest: :sha256)
      forged_note = DfeRb::Nfse::Note.new(forged)
      expect(forged_note).to be_signed
      expect(forged_note.signer(at: Time.utc(2024, 6, 15))).to be_untrusted
    end

    it "returns untrusted when the XML has no signature" do
      result = DfeRb::Signature.signer("<NFe/>", at: Time.utc(2024, 6, 15), **trust)
      expect(result).to be_untrusted
      expect(result.certificate).to be_nil
    end
  end
end

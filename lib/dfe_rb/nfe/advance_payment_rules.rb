module DfeRb
  module Nfe
    # How a remittance names the debit notes of an advance payment it settles (Ajuste SINIEF
    # 49/25, NT 2025.002 v1.60): on its items (det/gPagAntecipado/gRefNFe/refNFe, the group
    # VD), no longer in the header (ide/gPagAntecipado, the group BC). Whether each note
    # exists, is cancelled or is a debit note of type 06 (11VD03-10 and 11VD03-20, rej. 1147
    # and 1143) stays with SEFAZ. An NFC-e carries the group nowhere: 11BC01-10 refuses it in
    # the header until BC01-10 takes over, and VD01-10 on the item (both rej. 1146).
    module AdvancePaymentRules
      # VD01-20 and VD03-05 to VD03-30 (rej. 1338 to 1342), by tpAmb: 22/02/2027 in
      # homologação and 22/03/2027 in production.
      ITEM_ADVANCE_PAYMENT_RULES_SINCE = {"2" => Time.new(2027, 2, 22, 0, 0, 0, "-03:00"), "1" => Time.new(2027, 3, 22, 0, 0, 0, "-03:00")}.freeze
      # BC01-10 (rej. 1290), the header group refused: 29/03/2027 in homologação and
      # 26/04/2027 in production.
      HEADER_ADVANCE_PAYMENT_BARRED_SINCE = {"2" => Time.new(2027, 3, 29, 0, 0, 0, "-03:00"), "1" => Time.new(2027, 4, 26, 0, 0, 0, "-03:00")}.freeze
      ADVANCE_PAYMENT_MODEL = 55
      FIRST_NFE_YEAR = 2006

      private

      def check_advance_payments
        header = @ide["gPagAntecipado"]
        if header && in_force?(HEADER_ADVANCE_PAYMENT_BARRED_SINCE)
          add "ide/gPagAntecipado: the header no longer names the notes of an advance payment; " \
            "#{nfce? ? "an NFC-e names none" : "name them on the items (i.advance_payment_notes)"} (RV BC01-10, rej. 1290)"
        elsif header && nfce?
          add "ide/gPagAntecipado: an NFC-e can't carry the notes of an advance payment (RV 11BC01-10, rej. 1146)"
        end
        return unless in_force?(ITEM_ADVANCE_PAYMENT_RULES_SINCE)

        Array(@inf["det"]).each_with_index do |item, index|
          group = item["gPagAntecipado"] or next

          where = "det[#{index + 1}]/gPagAntecipado"
          if nfce?
            add "#{where}: an NFC-e can't carry the notes of an advance payment (RV VD01-10, rej. 1146)"
            next
          end
          if header
            add "#{where}: the note names the notes of an advance payment in the header (ide/gPagAntecipado) and on its " \
              "items; name them on the items only (RV VD01-20, rej. 1338)"
          end
          check_advance_payment_keys(where, advance_payment_keys(group))
        end
      end

      def check_advance_payment_keys(where, keys)
        own = @inf["@Id"].to_s.delete_prefix("NFe")
        keys.each_with_index do |key, index|
          path = "#{where}/gRefNFe[#{index + 1}]/refNFe"
          if keys.index(key) < index
            add "#{path}: #{key} is already named in gRefNFe[#{keys.index(key) + 1}] (RV VD03-05, rej. 1339)"
            next
          end
          if (problem = advance_payment_key_problem(key))
            add "#{path}: #{key} #{problem} (RV VD03-10, rej. 1340)"
            next
          end
          model = DfeRb::AccessKey.parse(key).model
          add "#{path}: #{key} is of model #{model}; an advance payment is billed on an NF-e, model 55 (RV VD03-20, rej. 1341)" unless model == ADVANCE_PAYMENT_MODEL
          add "#{path}: #{key} is this note's own key (RV VD03-30, rej. 1342)" if key == own
        end
      end

      def advance_payment_key_problem(key)
        return "is not a valid access key (format or check digit)" unless DfeRb::AccessKey.valid?(key)

        parsed = DfeRb::AccessKey.parse(key)
        return "has an unknown state, #{parsed.state_code}" if parsed.state.nil?

        year, month = 2000 + parsed.year_month[0, 2].to_i, parsed.year_month[2, 2].to_i
        later = issued_at && parsed.year_month > issued_at.strftime("%y%m")
        return "has an impossible year and month, #{parsed.year_month}" if year < FIRST_NFE_YEAR || !(1..12).cover?(month) || later
        return "has invoice number zero" if parsed.number.zero?
        return "has emission type zero" if parsed.emission_type.zero?

        person = parsed.tax_id.start_with?("000") && TaxId.valid_cpf?(parsed.tax_id[3..])
        "has an invalid issuer, #{parsed.tax_id}" unless person || TaxId.valid_cnpj?(parsed.tax_id)
      end

      def advance_payment_keys(group)
        references = group["gRefNFe"]
        references = [references].compact unless references.is_a?(Array)
        references.map { |reference| reference["refNFe"].to_s }
      end
    end
  end
end

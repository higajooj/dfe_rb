RSpec.describe DfeRb::Nfe::AdvancePaymentRules do
  let(:debit_note) { key(number: 1) }
  let(:other_debit_note) { key(number: 2) }
  let(:ns) { {"nfe" => NfeHelpers::NFE_NS} }

  def key(**parts)
    DfeRb::AccessKey.build(state: "SP", issued_at: Time.new(2026, 9, 1), tax_id: "11444777000161", series: 1, number: 3,
      numeric_code: "10000000", model: 55, **parts).value
  end

  def advance(*keys) = {"gPagAntecipado" => {"gRefNFe" => keys.map { |value| {"refNFe" => value} }}}

  def issues_of(items: [{}], ide: {}, id: nil)
    tree = {"ide" => {"mod" => "55", "tpNF" => "1", "finNFe" => "1", "tpAmb" => "1", "dhEmi" => "2027-03-22T09:00:00-03:00"}.merge(ide),
            "det" => items.map { |item| {"prod" => {"CFOP" => "5117"}}.merge(item) }}
    tree["@Id"] = id if id
    DfeRb::Nfe::Validator.new(tree).issues.grep(/rej\. (1146|1290|1338|1339|1340|1341|1342)\)/)
  end

  describe "on the items (VD01-20, VD03-05 to VD03-30)" do
    it "takes one or several notes per item" do
      expect(issues_of(items: [advance(debit_note), advance(debit_note, other_debit_note)])).to eq([])
    end

    it "refuses the same note twice on an item (VD03-05, rej. 1339)" do
      expect(issues_of(items: [advance(debit_note, debit_note)])).to eq([
        "det[1]/gPagAntecipado/gRefNFe[2]/refNFe: #{debit_note} is already named in gRefNFe[1] (RV VD03-05, rej. 1339)"
      ])
    end

    it "refuses a key SEFAZ can't read: its check digit, state, year and month or issuer (VD03-10, rej. 1340)" do
      wrong_digit = debit_note[0, 43] + ((debit_note[43].to_i + 1) % 10).to_s
      unknown_state = "99#{key[2, 41]}".then { |body| body + DfeRb::AccessKey.check_digit(body) }
      later = key(issued_at: Time.new(2027, 4, 1))
      bad_issuer = key(tax_id: "11444777000162")
      year_2000 = key(issued_at: Time.new(2000, 1, 1))
      number_zero = key(number: 0)

      expect(issues_of(items: [advance(wrong_digit, unknown_state, later, bad_issuer)])).to eq([
        "det[1]/gPagAntecipado/gRefNFe[1]/refNFe: #{wrong_digit} is not a valid access key (format or check digit) (RV VD03-10, rej. 1340)",
        "det[1]/gPagAntecipado/gRefNFe[2]/refNFe: #{unknown_state} has an unknown state, 99 (RV VD03-10, rej. 1340)",
        "det[1]/gPagAntecipado/gRefNFe[3]/refNFe: #{later} has an impossible year and month, 2704 (RV VD03-10, rej. 1340)",
        "det[1]/gPagAntecipado/gRefNFe[4]/refNFe: #{bad_issuer} has an invalid issuer, 11444777000162 (RV VD03-10, rej. 1340)"
      ])
      expect(issues_of(items: [advance(year_2000, number_zero)])).to eq([
        "det[1]/gPagAntecipado/gRefNFe[1]/refNFe: #{year_2000} has an impossible year and month, 0001 (RV VD03-10, rej. 1340)",
        "det[1]/gPagAntecipado/gRefNFe[2]/refNFe: #{number_zero} has invoice number zero (RV VD03-10, rej. 1340)"
      ])
    end

    it "takes a key of a CPF issuer" do
      expect(issues_of(items: [advance(key(tax_id: "52998224725"))])).to eq([])
    end

    it "refuses a key of another model, such as an NFC-e's (VD03-20, rej. 1341)" do
      nfce = key(model: 65)

      expect(issues_of(items: [advance(nfce)])).to eq([
        "det[1]/gPagAntecipado/gRefNFe[1]/refNFe: #{nfce} is of model 65; an advance payment is billed on an NF-e, model 55 (RV VD03-20, rej. 1341)"
      ])
    end

    it "refuses the note's own key (VD03-30, rej. 1342)" do
      expect(issues_of(items: [advance(debit_note)], id: "NFe#{debit_note}")).to eq([
        "det[1]/gPagAntecipado/gRefNFe[1]/refNFe: #{debit_note} is this note's own key (RV VD03-30, rej. 1342)"
      ])
    end

    it "refuses the notes in the header and on the items at once (VD01-20, rej. 1338)" do
      expect(issues_of(items: [advance(debit_note), {}], ide: {"gPagAntecipado" => {"refNFe" => [debit_note]}})).to eq([
        "det[1]/gPagAntecipado: the note names the notes of an advance payment in the header (ide/gPagAntecipado) and on its " \
        "items; name them on the items only (RV VD01-20, rej. 1338)"
      ])
    end

    it "asks it from 22/02/2027 in homologação and 22/03/2027 in production" do
      items = [advance(debit_note, debit_note)]

      expect(issues_of(items: items, ide: {"dhEmi" => "2027-03-21T23:59:00-03:00"})).to eq([])
      expect(issues_of(items: items, ide: {"tpAmb" => "2", "dhEmi" => "2027-02-21T23:59:00-03:00"})).to eq([])
      expect(issues_of(items: items, ide: {"tpAmb" => "2", "dhEmi" => "2027-02-22T00:00:00-03:00"}).size).to eq(1)
    end
  end

  describe "in the header (BC01-10, rej. 1290)" do
    let(:header) { {"gPagAntecipado" => {"refNFe" => [debit_note]}} }

    it "is taken until 29/03/2027 in homologação and 26/04/2027 in production" do
      expect(issues_of(ide: header.merge("dhEmi" => "2027-04-25T23:59:00-03:00"))).to eq([])
      expect(issues_of(ide: header.merge("tpAmb" => "2", "dhEmi" => "2027-03-28T23:59:00-03:00"))).to eq([])
    end

    it "is refused from then, pointing to the items" do
      message = "ide/gPagAntecipado: the header no longer names the notes of an advance payment; name them on the items " \
        "(i.advance_payment_notes) (RV BC01-10, rej. 1290)"

      expect(issues_of(ide: header.merge("dhEmi" => "2027-04-26T00:00:00-03:00"))).to eq([message])
      expect(issues_of(ide: header.merge("tpAmb" => "2", "dhEmi" => "2027-03-29T00:00:00-03:00"))).to eq([message])
    end
  end

  describe "through the builder" do
    let(:client) { nfe_client(NfeHelpers::FakeTransport.new) }

    def remittance(&block)
      client.build_invoice do |nfe|
        nfe.series 1
        nfe.number 8
        nfe.nature_of_operation "Remessa de venda para entrega futura"
        nfe.issued_at "2026-12-14T10:00:00-03:00"
        nfe.issuer tax_id: "11.444.777/0001-61", name: "EMPRESA TESTE LTDA", state_registration: "111111111111", tax_regime: :simples,
          address: {street: "Rua A", number: "100", district: "Centro", city_code: "3550308", city: "Sao Paulo", state: "SP", zip: "01001000"}
        nfe.recipient cnpj: "11222333000181", name: "CLIENTE",
          address: {street: "Rua B", number: "1", district: "Centro", city_code: "3304557", city: "Rio de Janeiro", state: "RJ", zip: "20000000"}
        nfe.item do |i|
          i.code "1"
          i.description "Produto"
          i.ncm "84713012"
          i.cfop "6117"
          i.unit "UN"
          i.quantity 2
          i.unit_price "10.00"
          i.icms csosn: "102", origin: :domestic
          i.pis cst: "07"
          i.cofins cst: "07"
          block.call(i)
        end
        nfe.payment :no_payment
      end
    end

    it "writes the notes on the item and passes the schema" do
      invoice = remittance do |i|
        i.advance_payment_notes debit_note
        i.advance_payment_notes [other_debit_note]
      end
      document = Nokogiri::XML(invoice.to_xml)

      expect(invoice.resolved["det"].first["gPagAntecipado"]).to eq(
        "gRefNFe" => [{"refNFe" => debit_note}, {"refNFe" => other_debit_note}]
      )
      expect(document.xpath("//nfe:det[1]/nfe:gPagAntecipado/nfe:gRefNFe/nfe:refNFe", ns).map(&:text)).to eq([debit_note, other_debit_note])
      expect(document.at_xpath("//nfe:ide/nfe:gPagAntecipado", ns)).to be_nil
      expect(DfeRb::Nfe::Schemas.nfe_issues(invoice.to_xml)).to eq([])
    end

    it "takes them by name when the item is built from a hash" do
      invoice = remittance { |i| i.__assign(advance_payment_notes: [debit_note, other_debit_note]) }

      expect(invoice.resolved["det"].first.dig("gPagAntecipado", "gRefNFe").size).to eq(2)
    end

    it "writes no group for an empty list" do
      invoice = remittance { |i| i.advance_payment_notes [] }

      expect(invoice.resolved["det"].first).not_to have_key("gPagAntecipado")
      expect(DfeRb::Nfe::Schemas.nfe_issues(invoice.to_xml)).to eq([])
    end
  end

  describe "on an NFC-e" do
    let(:nfce) { {"mod" => "65"} }

    it "refuses the notes on an item from 22/03/2027 in production and 22/02/2027 in homologação (VD01-10, rej. 1146)" do
      message = "det[1]/gPagAntecipado: an NFC-e can't carry the notes of an advance payment (RV VD01-10, rej. 1146)"

      expect(issues_of(items: [advance(debit_note)], ide: nfce)).to eq([message])
      expect(issues_of(items: [advance(debit_note)], ide: nfce.merge("dhEmi" => "2027-03-21T23:59:00-03:00"))).to eq([])
      expect(issues_of(items: [advance(debit_note)], ide: nfce.merge("tpAmb" => "2", "dhEmi" => "2027-02-22T00:00:00-03:00"))).to eq([message])
    end

    it "refuses them in the header with 1146 (11BC01-10), then with 1290 (BC01-10)" do
      header = nfce.merge("gPagAntecipado" => {"refNFe" => [debit_note]})

      expect(issues_of(ide: header.merge("dhEmi" => "2026-12-14T10:00:00-03:00"))).to eq([
        "ide/gPagAntecipado: an NFC-e can't carry the notes of an advance payment (RV 11BC01-10, rej. 1146)"
      ])
      expect(issues_of(ide: header.merge("dhEmi" => "2027-04-26T00:00:00-03:00"))).to eq([
        "ide/gPagAntecipado: the header no longer names the notes of an advance payment; an NFC-e names none (RV BC01-10, rej. 1290)"
      ])
    end

    it "is checked through the NFC-e builder" do
      invoice = nfce_invoice(item: {advance_payment_notes: [debit_note]}) { |nfce| nfce.issued_at "2027-03-22T10:00:00-04:00" }

      expect(invoice.issues).to include(a_string_matching(/VD01-10, rej\. 1146/))
    end
  end
end

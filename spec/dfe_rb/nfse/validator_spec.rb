RSpec.describe DfeRb::Nfse::Validator do
  let(:clock) { Struct.new(:now).new(Time.utc(2026, 11, 18, 14, 30)) }

  def issues(layout: :nt009, &block) = service_declaration(clock: clock, layout: layout, &block).issues

  it "accepts the ready declaration in both layouts" do
    expect(issues).to eq([])
    expect(issues(layout: :v1_01)).to eq([])
  end

  it "keeps the provider issuing the DPS to its CNPJ and regime: the Sefin reads the rest" do
    found = issues { |d| d.provider name: "ACME LTDA", address: taker_address }

    expect(found).to include(a_string_matching(/E0121/), a_string_matching(/E0128/))
  end

  it "checks the parties' check digits and the taker's address" do
    found = issues do |d|
      d.provider cnpj: "11444777000162"
      d.taker cnpj: "11222333000182"
    end

    expect(found).to include(a_string_matching(/prest\/CNPJ.*E0080/), a_string_matching(/toma\/CNPJ.*E0188/))
    expect(issues { |d| d.taker["end"] = nil }).to include(a_string_matching(/E0235/))
    expect(issues { |d| d.taker cnpj: NfseHelpers::PROVIDER }).to include(a_string_matching(/E0202/))
  end

  it "checks the Simples Nacional and special regimes against rates and withholdings" do
    expect(issues { |d| d.provider simples_regime: nil, simples: :none }).to include(a_string_matching(/E0162/))
    expect(issues { |d| d.prest["regTrib"].delete("regApTribSN") }).to include(a_string_matching(/E0166/))
    expect(issues { |d|
      d.iss_rate "2.00"
      d.provider special_regime: :self_employed
    }).to include(a_string_matching(/E0604/))
    expect(issues { |d| d.iss_rate "6.00" }).to include(a_string_matching(/more than 5%.*E0595/))
    mei = issues do |d|
      d.prest["regTrib"].delete("regApTribSN")
      d.provider simples: :mei
      d.iss_rate "2.00"
      d.withholding :taker
    end
    expect(mei).to include(a_string_matching(/E0600/), a_string_matching(/E0583/), a_string_matching(/E0710/))
  end

  it "refuses a rate or a withholding on a service the ISSQN doesn't tax" do
    found = issues do |d|
      d.issqn :immune
      d.iss_rate "2.00"
      d.withholding :taker
    end

    expect(found).to include(a_string_matching(/E0580/), a_string_matching(/E0602/))
  end

  it "checks the values against the service's" do
    found = issues do |d|
      d.unconditional_discount "1000.00"
      d.values { |v| v.base_adjustment rate: "150.00" }
    end

    expect(found).to include(a_string_matching(/vDescIncond.*E0431/), a_string_matching(/E0453/))
  end

  it "checks the PIS and the COFINS against their base and rates" do
    found = issues do |d|
      d.federal pis_cofins: {cst: "01", base: "1000.00", pis_rate: "0.65", pis: "7.00", cofins_rate: "3.00", cofins: "30.00", withholding: :pis_cofins_csll}
    end

    expect(found).to include(a_string_matching(/vPis: 7.0 is not.*\(6.5\) \(E0694\)/), a_string_matching(/E0724/))
    expect(found).not_to include(a_string_matching(/E0696/))
  end

  it "asks for the approximate taxes the provider's regime allows" do
    expect(issues { |d| d.approximate_taxes :not_informed }).to include(a_string_matching(/E0712/))
    expect(issues { |d|
      d.provider simples: :none, simples_regime: nil
      d.prest["regTrib"].delete("regApTribSN")
    }).to include(a_string_matching(/E0713/))
    expect(issues { |d| d.valores["trib"].delete("totTrib") }).to include(a_string_matching(/give the approximate taxes/))
  end

  it "asks for the groups some services carry" do
    expect(issues { |d| d.service national_code: "070201" }).to include(a_string_matching(/E0370/))
    expect(issues { |d| d.service national_code: "120101" }).to include(a_string_matching(/E0390/))
    expect(issues { |d| d.service municipal_code: "000" }).to include(a_string_matching(/E0315/))
  end

  it "checks the series, the dates and the replaced note's reason" do
    expect(issues { |d| d.series 50_000 }).to include(a_string_matching(/E0010/))
    expect(issues { |d| d.service_date Date.new(2026, 11, 19) }).to include(a_string_matching(/E0015/))
    expect(issues { |d| d.replaces nfse_key, reason: :other }).to include(a_string_matching(/E0078/))
  end

  it "lets 99.01.01 carry the obra group, and keeps the imovel group to real estate" do
    optional = issues do |d|
      d.service national_code: "990101"
      d.serv["obra"] = {"cCIB" => "12345678"}
    end

    expect(optional).not_to include(a_string_matching(/E0372/))
    expect(issues { |d| d.ibs_cbs operation_indicator: "020101" }).to include(a_string_matching(/E0932/))
    expect(issues(layout: :v1_01) { |d| d.ibs_cbs operation_indicator: "020101" }).to include(a_string_matching(/E0932/))
    expect(issues { |d| d.ibs_cbs operation_indicator: "020202" }).to include(a_string_matching(/E0932/))
    expect(issues(layout: :v1_01) { |d| d.ibs_cbs operation_indicator: "020202" }).not_to include(a_string_matching(/E0932/))
    expect(issues { |d| d.ibs_cbs real_estate: {city_code: NfseHelpers::CAMPO_GRANDE} }).to include(a_string_matching(/E0928/))
  end

  it "rounds the PIS half to even, within a cent, and reads the production deduction rate" do
    pis = ->(value) { issues { |d| d.federal pis_cofins: {cst: "01", base: "100.50", pis_rate: "1.00", pis: value} } }

    expect(pis.call("1.00")).not_to include(a_string_matching(/E0694/))
    expect(pis.call("0.99")).not_to include(a_string_matching(/E0694/))
    expect(pis.call("1.02")).to include(a_string_matching(/E0694/))
    expect(issues(layout: :v1_01) { |d| d.values { |v| v.deductions rate: "150.00" } }).to include(a_string_matching(/vDedRed\/pDR.*E0453/))
  end

  it "names each approximate tax's own code, and survives an amount it can't read" do
    found = issues do |d|
      d.provider simples: :none
      d.prest["regTrib"].delete("regApTribSN")
      d.approximate_taxes federal: "1.00", state: "2000.00", municipal: "1.00"
    end

    expect(found).to include(a_string_matching(/vTotTribEst.*E0703/))
    expect { service_declaration(clock: clock) { |d| d.received "abc" }.issues }.not_to raise_error
  end

  it "refuses a series that isn't digits in the production layout" do
    xml = service_declaration(clock: clock, layout: :v1_01).to_xml.sub("<serie>1</serie>", "<serie>abc</serie>")

    expect(DfeRb::Nfse::Layouts.fetch(:v1_01).dps_issues(xml)).to include(a_string_matching(/'abc'/))
  end

  it "refuses a city outside the IBGE table" do
    expect(issues { |d| d.service city_code: "5002799" }).to include(a_string_matching(/cLocPrestacao: 5002799.*E0302/))
  end

  it "requires the IBS/CBS from October 2026 under NT 009, the Simples Nacional's from 2027" do
    regular = issues do |d|
      d.__data.delete("IBSCBS")
      d.provider simples: :none
      d.prest["regTrib"].delete("regApTribSN")
      d.approximate_taxes federal: "100.00", state: "0", municipal: "20.00"
    end

    expect(regular).to include(a_string_matching(/01\/10\/2026.*E0855/))
    expect(issues { |d| d.__data.delete("IBSCBS") }).to eq([])
    expect(issues(layout: :v1_01) { |d| d.__data.delete("IBSCBS") }).to eq([])
  end

  it "checks the recipient in either layout" do
    %i[nt009 v1_01].each do |layout|
      found = issues(layout: layout) { |d| d.recipient cnpj: "11222333000180", name: "X", address: {foreign: {country: "US"}, city_code: "5002799"} }
      path = (layout == :nt009) ? "dest" : "IBSCBS/dest"

      expect(found).to include(a_string_matching(/\A#{path}\/CNPJ.*E0911/))
      expect(issues(layout: layout) { |d| d.recipient_indicator 1 }).to include(a_string_matching(/\A#{path}: name.*E0910/))
      expect(issues(layout: layout) { |d|
        d.recipient cnpj: NfseHelpers::TAKER, name: "X"
        d.recipient_indicator :taker
      }).to include(a_string_matching(/\A#{path}: no recipient.*E0908/))
    end
  end

  it "follows each layout's foreign trade declarations" do
    trade = ->(tags) { ->(d) { d.service foreign_trade: tags } }

    expect(issues(&trade.call("movTempBens" => 2))).to include(a_string_matching(/nDUIMP.*E0352/))
    expect(issues(&trade.call("movTempBens" => 3))).to include(a_string_matching(/nDUE.*E0356/))
    expect(issues(&trade.call("movTempBens" => 1, "nDUE" => "26BR0000000001"))).to include(a_string_matching(/no nDUIMP or nDUE.*E0354/))
    expect(issues(layout: :v1_01, &trade.call("movTempBens" => 2))).to include(a_string_matching(/nDI.*E0352/))
    expect(issues(layout: :v1_01, &trade.call("movTempBens" => 3))).to include(a_string_matching(/nRE.*E0356/))
  end

  it "checks the foreign trade adjustment of the IBS/CBS base, which may be negative" do
    adjust = ->(value, issqn) {
      issues { |d|
        d.issqn issqn
        d.base_adjustment foreign_trade: value
      }
    }

    expect(adjust.call("-10.00", :export)).not_to include(a_string_matching(/E0500|E0501|negative/))
    expect(adjust.call("10.00", :taxable)).to include(a_string_matching(/E0500/))
    expect(adjust.call("-1000.001", :export)).not_to include(a_string_matching(/E0501/))
    expect(adjust.call("-1000.01", :export)).to include(a_string_matching(/E0501/))
  end

  it "asks 17.10 for its event, and lets it name another city" do
    event = ->(code, city) { issues { |d| d.service national_code: code, event: {city_code: city} } }

    expect(issues { |d| d.service national_code: "171001" }).to include(a_string_matching(/E0390/))
    expect(issues(layout: :v1_01) { |d| d.service national_code: "171001" }).not_to include(a_string_matching(/E0390/))
    expect(event.call("171001", "5208707")).not_to include(a_string_matching(/E039[0345]/))
    expect(event.call("120101", "5208707")).to include(a_string_matching(/E0393/))
    expect(event.call("171001", NfseHelpers::CAMPO_GRANDE)).to include(a_string_matching(/E0394/))
    expect(event.call("171001", "5002799")).to include(a_string_matching(/E0395/))
    %i[nt009 v1_01].each do |layout|
      kept = ->(code) { issues(layout: layout) { |d| d.service national_code: code, event: {name: "FEIRA"} } }

      expect(kept.call("010101")).to include(a_string_matching(/E0392/))
      expect(kept.call("990101")).not_to include(a_string_matching(/E0392/))
    end
  end

  it "keeps the amount received and the issuing intermediary's name out of NT 009" do
    intermediary = ->(d) {
      d.issuer_type :intermediary
      d.intermediary cnpj: "11222333000181", name: "INTERMEDIARIO SA"
    }

    expect(issues(&intermediary)).to include(a_string_matching(/E0295/))
    expect(issues(&intermediary)).not_to include(a_string_matching(/E0423/))
    expect(issues(layout: :v1_01, &intermediary)).to include(a_string_matching(/E0423/))
    expect(issues { |d| d.received "1000.00" }).to include(a_string_matching(/E0424/))
  end

  it "asks the name of the taker under NT 009, unless it issues the DPS" do
    unnamed = ->(d) { d.toma.delete("xNome") }

    expect(issues(&unnamed)).to include(a_string_matching(/E0233/))
    expect(issues { |d|
      d.issuer_type :taker
      unnamed.call(d)
    }).not_to include(a_string_matching(/E0233|E0225/))
    expect(issues { |d| d.issuer_type :taker }).to include(a_string_matching(/E0225/))
    expect(issues(layout: :v1_01) { |d| d.issuer_type :taker }).not_to include(a_string_matching(/E0225/))
  end

  it "lets a rental through to the Sefin, E0309 being of what municipalities share" do
    expect(issues { |d| d.service national_code: "990401" }).not_to include(a_string_matching(/E0309/))
  end

  it "limits the operation of a service in maritime waters (E0915)" do
    expect(issues { |d| d.service city_code: "0000000" }).to include(a_string_matching(/E0915/))
    expect(issues { |d|
      d.service city_code: "0000000"
      d.ibs_cbs operation_indicator: "100301"
    }).not_to include(a_string_matching(/E0915/))
  end

  it "checks the IBS/CBS group's own consistency" do
    found = issues do |d|
      d.ibs_cbs class_code: "200001", recipient_indicator: 1, operation_type: :prepaid
      d.serv["cServ"].delete("cNBS")
    end

    expect(found).to include(a_string_matching(/E0959/), a_string_matching(/E0910/), a_string_matching(/E0904/), a_string_matching(/E0905/))
  end
end

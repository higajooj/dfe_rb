# Changelog

## 0.26.1

- NF-e distribution now recognizes a `distNSU` consumption block (656) when SEFAZ sends a positive `ultNSU` and a zero `maxNSU`. The result keeps both NSUs and the original XML, and advises waiting one hour from receipt. Resume from the last successful batch to avoid skipping documents.

## 0.26.0

- **The notes of an advance payment go on the item** (NT 2025.002 v1.60, Ajuste SINIEF 49/25). From 01/01/2027, a sale for future delivery paid in advance is billed on a debit note of type 06, and each remittance names that note on the items it delivers. Use `i.advance_payment_notes debit_note_key, ...` (`det/gPagAntecipado/gRefNFe/refNFe`, up to 99 keys; each call adds to the list). This works on SEFAZ's schema from 14/12/2026. The validator follows the NT's dates:
  - From 22/03/2027 in production (22/02/2027 in homologação), it refuses on the item group: the same key twice (VD03-05, rej. 1339), a key with a wrong check digit, state, year and month or issuer, or a number or emission type of zero (VD03-10, 1340), a key of a model other than 55 (VD03-20, 1341), the note's own key (VD03-30, 1342), and the group on the items and in the header at once (VD01-20, 1338).
  - From 26/04/2027 in production (29/03/2027 in homologação), it refuses the header group, `ide/gPagAntecipado` (BC01-10, 1290).
  - An NFC-e carries the group nowhere. The item group is refused from the item rules' dates (VD01-10, 1146). The header group is refused with 1146 until BC01-10 takes over with 1290.
  - SEFAZ checks that each note exists, isn't cancelled and is of type 06 (11VD03-10 and 11VD03-20).
- The NF-e layout is PL_010i_v1.02's (07/12/2026, production 14/12/2026). It also brings `tpNFDebito` 09, `gIdentificacaoAdicional`, `gContranotaPR`, `cCIBObra`, `nDPI`, `identProd`, `indBemMovelUsado` 2 and 3, `gRedBC`, `indTransicao408`, `gTransfCred/competApur` (required), `gEstornoCred/dPerda`, `xDecPag` and `DFeReferenciado/indRefPerda`, all reachable by tag. The package's events folder (NT 2026.011) isn't bundled yet.
- **Breaking:** an item's `DFeReferenciado` is a list in `resolved` and in a parsed note (`[{"chaveAcesso" => ...}]`), since v1.60 lets a debit note of a loss in stock reference up to 99 documents. `i.referenced_dfe` adds one group per call, so give its key and `item_number:` in the same call. The validator's reference rules read every one.
- B09-20's new wording exempts the credit note of type 01 and the debit notes of types 04 and 06 from a state's limit on a late `dhEmi`. The gem checks no such limit on an NF-e, so nothing changes. The CT-e's `gPagAntecipado` belongs to the CT-e layout and stays in its `ide`.
- The manifest follows NT 2025.002 v1.60 for the group VD (`current: "1.60"`) and lists PL_010i_v1.02. The rest of v1.60, including the rules it changes on 14/12/2026 that the gem already checks (VC02-40's rej. 1193 becomes VC02-60 from 22/03/2027), is issue 37.

- **NFS-e issuing in produção restrita** follows NT 009's Release 2: the `:nt009` layout is now the package of 24/11/2026 (`esquemas-xsd-producao-restrita-20261124`), whose `indDest` and `dest` are the DPS's own (2.11), `indDest` even without the IBS/CBS group. `recipient` and `recipient_indicator` work in the DPS and in `ibs_cbs` under both layouts. The production layout (`:v1_01`) is unchanged; the CGNFS-e schedules NT 009 there for 07/12/2026.
- The `:nt009` rules follow the Anexo I of 24/11/2026: `nDUIMP` and `nDUE` (E0352 to E0356), the event of 17.10 and its city (E0390, E0393 to E0395), `vAjusteBCIBSCBSComExt` (`base_adjustment foreign_trade:`, which may be negative; E0500, E0501), the taker and the intermediary who issue and their names (E0225, E0233, E0295), no `vReceb` (E0424, where E0423 asked for it) and the operations in maritime waters (E0915). The services 99.03 and 99.04 are no longer refused with E0309, a rule of the notes municipalities share. Under both layouts, only the services that carry an event take `atvEvento` (E0392).
- `Nfse::Client#event` reads an event that exists: the Sefin answers a list (`eventos`), each event's GZip in Base64 twice, where its OpenAPI gives `eventoXmlGZipB64`. The log leaves that document out too.
- `Nfse::Client#find`, `#issued?` and the recovery of a lost answer work in produção restrita, which refuses a DPS's Id with its prefix (E2400): the client asks again by its 42 digits. `IssueResult#id` is always the DPS's Id, where the Sefin puts the NFS-e's in `idDps`.
- `Nfse::Client#agreement` and `#rates` say when the Parametrização is off the air (produção restrita's answers HTTP 404 at every address), and raise `TransportError` for an answer without JSON.

## 0.25.0

- **Offline ICP-Brasil signer verification** (`DfeRb::Signer.verify`, `DfeRb::Signature.signer`, `DfeRb::Signature.certificate`, `DfeRb::Nfe::Signature.signer`, `DfeRb::Nfse::Signature.signer` and `DfeRb::Nfse::Note#signer`): checks that a document's embedded X.509 certificate chains to an ICP-Brasil root CA through the bundled intermediate ACs at the signing time (`at:`), honors `basicConstraints` and `keyUsage`, and (when `tax_id:` is given) matches the emitter's CNPJ root or CPF from `subjectAltName` otherName `2.16.76.1.3.3` / `2.16.76.1.3.1` (falling back to the CN). Returns a structured `DfeRb::Signer::Result` distinguishing `:trusted`, `:untrusted` (self-signed, outside ICP-Brasil, CA/keyUsage violation or forged issuer), `:unknown_issuer` (unbundled ICP-Brasil intermediate), `:not_valid_at_time` and `:tax_id_mismatch`. Strictly offline (no AIA fetching, no CRL/OCSP revocation checks).
- Bundles ICP-Brasil signer roots (`DfeRb::SIGNER_ROOTS_BUNDLE`, covering AC Raiz unnumbered, v1, v2, v5, v6, v10, v11, v12 and v13 — separate from the TLS store `DfeRb::CA_BUNDLE`) and 323 verified intermediate ACs (`DfeRb::SIGNER_INTERMEDIATES_BUNDLE`) built reproducibly by `script/update_icp_brasil` (`rake certs:update` / `rake certs:check`) from ITI's `ACcompactadox.zip`, recorded in `lib/dfe_rb/data/manifest.yml`.
- `DfeRb::Certificate.cnpj_of` and `DfeRb::Certificate.cpf_of` (with CN `:CPF` fallback and ASN.1 decoding guards).
- XML signature verification requires a unique local reference and can check a caller's designated payload and signature. NFS-e business fields, substitution details, and the canonical digest all come from the single national `infNFSe`.

## 0.24.0

- **CT-e 4.00** (modelo 57), all six modals, through `DfeRb::Cte::Client.new(certificate:, uf:)` (MOC 4.00 and its Anexo I). `build_waybill` builds it (English names over the official XSD, every field also by tag), `issues` lists what is wrong locally, `sign` signs it and `authorize` sends it synchronously (`CTeRecepcaoSincV4`, GZip in Base64, one waybill per request) to MG, MS, MT, PR or SP, to the SVSP for AP, PE and RR, and to the SVRS for the others. `AuthorizationResult#authorized?` takes 100 and 150 with a complete, verified `protCTe`; `authorize!` raises `Cte::Rejected` or `ConsumptionBlocked`. A lost or incomplete answer, or a 204, is resolved by consulting the key and checking the protocol and the digest (`recovered?`, `Cte::Conflict`); a 539 for another key raises `Conflict` with `existing_key` when SEFAZ's text names it.
- The gem derives the key, `cUF`, `cMunEnv`, `xMunEnv` and `UFEnv` from the issuer's address, `cMunIni` and `cMunFim` from the sender and recipient, the IBGE city names, the modal and its version, `indIEToma`, the homologação party names (G002 to G005), `vRec`, the ICMS base and amount, the DIFAL, the IBS/CBS rates and `vTotDFe`, the cargo's measure labels, the installments' numbers and the QR code at the authorizer's address. Each modal (`road`, `air`, `water`, `rail`, `pipeline`, `multimodal`) is checked against its own XSD. A complement (`cte.complement key`) and a substitute (`cte.substitute key, change_taker: true`) go through the same builder.
- `Cte::Validator` checks the rules of Anexo I that need no SEFAZ register, NT 2024.001 v1.04's limits on referenced keys (6 months, 12 and 24), NT 2025.001 v1.14b's IBS/CBS (`IBSCBS`, `vTotDFe`, `gCompraGov`, 4-digit cStat) and NT 2026.004 v1.01's net value and 2027 `vTotDFe`. `sign` refuses a certificate that isn't the issuer's or has expired, and a QR code that doesn't match the key.
- `consult`, `status` and the events: `cancel` (110111), `correct` (110110, refusing the fields MOC 13.1 and NT 2024.001 bar, rej. 681), `deliver` and `cancel_delivery` (comprovante de entrega), `report_delivery_failure` and `cancel_delivery_failure` (insucesso de entrega), `record_multimodal`, `link_payment` and `cancel_payment_link` (NT 2026.001 v1.01, 110300 and 110301); as the taker, `disagree` and `cancel_disagreement` (610110, 610111) and `claim_presumed_credit` (211110, sent only to the SVRS). Each returns an `EventResult` (`registered?`, `protocol`, `proc_xml`, `filename`).
- Contingency: `cte.contingency :svc` picks the state's SVC (`tpEmis` 7 for MS, MT, SP and the SVSP, 8 for MG, PR and the SVRS) and sends `authorize`, `consult` and `cancel` there; `client.status(contingency: true)` tells whether it is active (113). `cte.contingency :offline, since:, reason:` issues off-line (NT 2026.004, `tpEmis` 2, replacing FS-DA), the QR code's `sign` signed with the certificate.
- `DfeRb::Cte::Distribution::Client`: the Ambiente Nacional's `CTeDistribuicaoDFe` (NT 2015.002), with `distribute`, `fetch_nsu` and their `!` forms, returning `WaybillDocument` (`cteProc`) and `EventDocument` (`procEventoCTe`). The schema's `dhResp` has no offset, so `responded_at` is read in UTC and `response_xml` keeps it as sent. Every `docZip` must carry an NSU, a 138 `distNSU` its `ultNSU` and `maxNSU`, and a `consNSU` exactly the one asked for.
- Every distribution (NF-e, MDF-e, CT-e) now refuses an answer whose `ultNSU` exceeds its `maxNSU` or whose batch repeats an NSU, and takes cStat 473 as a refused certificate (`:certificate`).
- The schema packages PL_CTe_400_NT2026.005 RTC SN_1.00_corr (11/11/2026) and PL_CTeDistDFe_100, and the manifest's rows for the MOC, its Anexo I and NT 2015.002, 2024.001, 2025.001, 2026.001 and 2026.004.
- Not covered yet: the CT-e OS (modelo 67), the CT-e Simplificado, the GTV-e (modelo 64) and the DACTE.

## 0.23.0

- `Nfse::Note#signature_problem` (and `signed?`) checks the Sefin's signature over `infNFSe`, the one referencing `NFS` + the key, apart from the DPS's inside it: nil when its digest and value check out with the certificate it carries, else why not. `DfeRb::Signature.verify` takes `of:`, the Id whose signature to check in a document signed more than once; without it, the first signature is checked, as before.

## 0.22.0

- `Nfse::Note` reads what an issuer and a taker keep of a note: `provider` (from `emit`), `taker` and `intermediary` (`Nfse::Party`: tax_id, nif, name, municipal_registration, city_code, email), `service` (`Nfse::Service`: cTribNac, cTribMun, description, NBS, place of service and the Sefin's `xTribNac`), `issued_at`, `competence_on`, `series`, `dps_number`, `environment`, `incidence_city_code`, `service_amount` and the discounts as BigDecimal, `iss_withholding` (`:none`, `:taker`, `:intermediary`) and `withheld` (`Nfse::Withholdings`: the ISSQN when withheld, vRetCP, vRetIRRF, vRetCSLL, and vPis and vCofins when tpRetPisCofins says they were withheld), with `total_withheld` (vTotalRet, else the sum).

## 0.21.0

- **NFS-e of the Padrão Nacional**, through the Sistema Nacional NFS-e (issue 27). `DfeRb::Nfse::Client.new(certificate:, city:)` builds the DPS (`build_declaration`, English names over the official XSD, every field also by tag), validates and signs it (RSA-SHA256), and sends it to the Sefin Nacional (`issue`, `issue!`, POST /nfse, JSON over mutual TLS with the XML in GZip and Base64), which answers with the NFS-e (`IssueResult#nfse_xml`, `#note`). A lost answer, a success without a readable NFS-e, or E0014 is resolved by looking the DPS up (GET /dps/{id}) and checking the note found: its key, its DPS's Id and the digest of its `infDPS`, computed (`recovered?`, `Conflict`). `consult`, `find`, `issued?`, `cancel` (101101), `request_cancellation` (101103), `confirm` and `reject` as provider, taker or intermediary, `event` and `events`; the ADN's `distribute` by NSU, and the municipal parameters `agreement` and `rates`.
- Two layouts, both numbered 1.01 (`Nfse::Layouts`): `:v1_01`, the package of 09/02/2026 that production validates, and `:nt009`, NT 009's package of 20/10/2026 that produção restrita runs and that refuses the other (E1235, seen live). The client builds the one of its environment; `layout:` picks another.
- The gem derives the DPS Id, `tpAmb`, `dhEmi` in the issuing city's offset, `dCompet`, `serie`, `tpEmit`, `verAplic`, `finNFSe`, `indDest` and a MEI's `indTotTrib`. `Nfse::Validator` checks the rules of Anexo I that need nothing but the DPS, each naming its E-code (identities, what the issuer type fills, regimes against rates and withholdings, values, PIS/COFINS, the groups some services carry, the IBS/CBS group, E0855 under NT 009).
- `DfeRb::Signature.sign` takes `digest: :sha256` (RSA-SHA256 and a SHA-256 digest). `verify` takes the digests a document allows (`digests:`, SHA-1 by default, so a restored NF-e or MDF-e signed in SHA-256 is still refused) and the Id the signature must reference (`id:`). `Formatter` writes the NFS-e's `TSDec` and `TSData` types. The mutual TLS connection (`DfeRb::MutualTls`) is shared by the SOAP and the REST transports.
- `DfeRb::NameIndex` caches the builder's names per element instead of per path, which two layouts of one document share.
- Verified live in produção restrita on 18/11/2026: the DPS and an event pass the schema and the signature and reach the registers' checks (E0084, E1831), lookups, distribution and parameters answer as the client reads them. The Sefin needs the XML declaration naming UTF-8 (E1229), and the ADN's distribution needs the taxpayer named (`cnpjConsulta`), or it answers REJEICAO with no error. A lifecycle needs an issuer registered in a municipality of the national issuer (`spec/live/nfse_homologacao_spec.rb`).

## 0.20.0

- NT 2026.006 v1.01, the link to the payment transaction (production 14/12/2026): `nfe.payment_link :pix, transaction_id:, receiver_cnpj:, psp_cnpj_base:` writes the group YC (`gPgtoVinc`, `nPag` numbered), checked against IT 2026.001's table (`Tables.payment_link_methods`, YC05-10, rej. 1273), the receiver's CNPJ (YC06-10, rej. 1274) and repeated `nPag` or `idTransacao` (YC03-10, YC04-20, rej. 215). `Client#link_payment` sends the event 110300 for a note already authorized, and `Client#cancel_event` the generic cancellation 110001 (`Events.detail_issues` checks the detail of each). The package has no `envEventoNFe_v9.99.xsd`, so the envelope stays the generic one.
- NT 2026.005 v1.00, the IBS and the CBS of the Simples Nacional (production 14/12/2026): `ibs_cbs_regime:` on the issuer (`tpRegimeIBSCBS`), `simples_activity` on the item (`cAtivSN`), `simples_ibs:` and `simples_cbs:` on `i.ibs_cbs` (`gTribSN`, with `gIBSSN` and `gCBSSN`) and the totals `IBSCBSTot/gTribSN` the gem writes from them. By the table of §2.3 (`Nfe::SimplesIbsCbs`) the gem leaves `gIBSCBS` out for a CRT 1 without the regular regime, and fills the CBS of `gIBSCBS` at zero for a CRT 2 without it. The validator checks the totals (W59h-10, W59h-20, W59i-10, W59j-10; rej. 1275, 1276, 1277, 1284), refuses an `IBSCBS` on a MEI's note and `tpRegimeIBSCBS` where the NT doesn't name it, and flags `cAtivSN` and the groups the table bars. `Nfe::Events.detail_issues("412140", xml)` checks the detail of event 412140, generated by the Administração Tributária, against its schema.
- NT 2026.008 v1.01, the net value (production 14/12/2026): `net_unit_price:` (`vUnComLiq`) or `net_amount:` (`vProdLiq`) on an item, with the other worked out (I11c-20) and `vProdLiqTot` written as their sum; the validator checks them (I11c-20, W01a-10, W01a-20; rej. 1279, 1282, 1283). `i.icms forecast_amount:` writes the ICMS expected at the supply of an advance payment (NB01, `ICMSPrevistoPagtoAntecip`), checked on the NFC-e, on other notes and, from 01/03/2027 in production and 01/02/2027 in homologação, where it is missing (NB01-10, NB01-20, NB01-30; rej. 1280, 1281). RV B25-80 (rej. 1001) is checked with its four exceptions: a debit or credit note, or the receipt of a payment, carries IBS and CBS only. VB01-10 and VB01-20 skip an import (CFOP 3xxx). UB16-10 is gone from the NT, so the IBS/CBS base the gem fills is a default no longer compared.
- NT 2026.008 contradicts itself on whether `vProd` carries IBS, CBS and IS from 2027. The gem follows the field table and the rules (it does, and is the gross value you give) and sums `vItem` by the rule's own addends, as before; the reading is `Totals::VITEM_ADDS_IBS_CBS_IS`, explained in the README.
- The schemas follow the package PL_010h_v1.03 (13/11/2026): `nfe_4.00` gains `tpRegimeIBSCBS`, `cAtivSN`, `gTribSN` (`gIBSSN`, `gCBSSN`), `vUnComLiq`, `vProdLiq`, `vProdLiqTot`, `ICMSPrevistoPagtoAntecip` and `gPgtoVinc`, and `Evento_PL_010h_v1.03` ships the detail schemas of events 110300 and 412140. The NFC-e's `IBSCBS` no longer takes `gIBSCBSMono` in the schema. The Portal's aviso of 13/11/2026 moved NT 2026.005, 2026.006 and 2026.008 to 14/12/2026 in production.
- How a return references its note (NT 2025.002 v1.53): `DfeRb::Nfe::ReferenceRules` checks that a return carries one header key (B25-40, rej. 255, from 09/11/2026 in homologação and 16/11/2026 in production; a complement and the credit notes 01, 03 and 04 always did), references its note in the header or on every item but those of CFOP 5921 and 6921 (VC02-14, 321, from 01/09 and 03/11/2026) and never in both (VC02-05, 1010), that the items of a note reference one document (VC02-30, 1130) and the items of a return one issuer (VC02-40, 1193). VC02-20 (1072, a key and item referenced twice) is written but waits for a date, `ReferenceRules::DUPLICATE_ITEM_REFERENCE_SINCE`, which the NT leaves at "implementação futura". The items of a return take `i.referenced_dfe key: "...", item_number: 1`. The README has a section on them.
- From 2027, UB12-10's exception for a return or a complement reads the AAMM of the notes it references, in the header and on the items: one that references only notes of 2027 on needs IBS/CBS on a regime normal note (it used to be exempt whatever it referenced). When the notes are of both years, or none can be read, it stays exempt and SEFAZ judges.
- The manifest says which rules of v1.52 and v1.53 the gem leaves to SEFAZ: 3BA02-50 to 3BA02-68, VC02-50 and VC03-20.
- An issuer without IE (NT 2026.007 v1.11, 26/10/2026 in homologação and 16/11/2026 in production): `DfeRb::Nfe::NoIeRules` refuses an NFC-e without IE until 2033 (C17-42, rej. 156), an issuer by CPF (C17-43, 157), an `IEST` (C18-50, 158), an ICMS or ICMSUFDest group but on a return and the credit note 03 (N01-10, 161), and an item without the IBS/CBS group (UB12-11, 162). I08-191 (159) follows the same days. The README says which LCC and CCC checks stay with SEFAZ.
- `Nfe::Client` sends a note that names no IE for its issuer to the SVRS, whatever its `uf` (C17-11, rej. 166): `authorize`, `resume` and the lookup of its key after a lost answer. `consult`, `cancel` and `correct` take `via: :svrs` for it (1P10-40). A lot can't mix such notes with others. `Endpoints.resolve` takes `authorizer:` and `Nfe::Document#without_state_registration?` tells the note.
- The manifest follows NT 2026.007 v1.11 (`b13006ce…`) and names what it leaves to SEFAZ.
- NT 2023.002 v1.02 (read in full): **no inutilização in AC, BA and SP** since 11/11/2026, in homologação and in production (Ajustes SINIEF 38/2026 and 40/2026; RV I01a, rej. 998). `Nfe::Client#inutilize` (and the NFC-e's) for an issuer of those states raises `DfeRb::Nfe::Unsupported` before sending anything, with a message naming the Ajustes. It raises the same when any state answers 998 "Serviço Desativado" or HTTP 404. `Nfe::Retirements.inutilization_off?(uf, time)` tells which states.
- **The asynchronous authorization lot ends** (RV GAP03a-6, rej. 129): SEFAZ rejects `indSinc` 0 from 01/02/2027 in homologação and 05/04/2027 in production. `Nfe::Client#authorize` with two or more notes still sends the lot until then, and warns once (`[dfe_rb] DEPRECATION: ...`); from those days, by the clock of the request or any note's `dhEmi`, it raises `ValidationError` naming RV GAP03a-6 and rej. 129 before sending. Send several notes one call each (README, "Several notes, results and errors"). A single note is unaffected.
- **Deprecated, to be removed in a release after 05/04/2027**: `Nfe::Client#resume` and the receipt query (`:authorization_return`, `Requests.lot_return`), which go with the lot; `resume` warns once. See the README's "Deprecations". `DfeRb::Deprecation.silenced = true` turns the notices off.
- `StatusCodes::SYNCHRONOUS_REQUIRED` (129) and `SERVICE_OFF` (998), `Nfe::Document#issued_at`.
- RV 1C17-38 (rej. 781) now covers models 55 and 65, and 3B08-100 skips AC, BA and SP: both are SEFAZ's checks, nothing local. The NT's schema change against invalid characters names no package.
- The specs' test certificates start in 2020 instead of a minute before the wall clock, which failed the specs that travel to an earlier time.
- The off-line NFC-e QR code's signature (`Nfce::QrCode.offline`) stays raw standard Base64, `+`, `/` and `=` included, as NT 2026.003 §4.3.2 (Tabela 2, 8th parameter, and its model URL) prints it; the code cites it, and a spec covers a signature holding all three. `QrCode.parse` and `signed_by?` now also read one a URL encoder touched (percent-encoded, `+` turned into spaces, or URL-safe Base64, padded or not), so a note's QR code printed in any of those forms still verifies. `QrCode.normalize_signature` does it. Whether each state's consultation page decodes the raw `+` is still to be confirmed in homologação (issue 4).

- The manifest's `awaiting` records the live homologação checks of 16/11/2026 (issue 24): MS's NFC-e page doesn't check an off-line QR code's signature, BA's homologação still inutilizes, and the SVRS takes an issuer without IE of SP but not of MS or RS, nor its consult and events yet. The returns of NT 2025.002 v1.53 were authorized and rejected (255, 321, 1010, 1130, 1193) as the validator says.

## 0.19.0

- The DANFE Simplificado Tipo 2 (NT 2026.002 v1.11, NT 2026.003): an NF-e with `nfe.print_format :simplified_type_2` (`tpImp` 6), for a counter sale an NFC-e would cover, gets the NFC-e's QR code version 3 in `infNFeSupl`, at the NFC-e's addresses of its state, and `invoice.qr_code`, `consult_url` and the same on `SignedInvoice` and `AuthorizationResult`. It defaults to a final consumer (`indFinal` 1), whose IE it keeps, and in homologação to the first item's description RV I04-10 requires. `nfe.contingency :offline` issues it off-line (`tpEmis` 9), its QR code signed with the client's certificate. `Nfe::Client#sign` adds `infNFeSupl` to one handed in unsigned and refuses one signed without it (394), but a note of the Regime Especial NFF.
- `DfeRb::Nfce::Validator` checks it with the rules NT 2026.002 gives "NFC-e or NF-e with DANFE Simplificado Tipo 2": an internal exit of a normal note to a final consumer, in person or delivered (706, 707, 715, 716, 717), the CFOPs, CSTs and CSOSNs (725, 766, 383, 382, 386), the groups it bars (708, 760, 742, 807...), freight only on a home delivery (753), the QR code's parameters and its version 3 (ZX02-220, 672), and no SVC, whose key the schema's QR code doesn't take. The NFC-e's own rules (payments, carrier, the consumer's IE, the IBS/CBS groups of modelo 65) stay with the NFC-e. Both bar a pickup place (F01-10, 669).
- A note with a QR code issued on-line reaches SEFAZ within 5 minutes of `dhEmi` (B09-40, 704). `authorize` looks a late one up first: it returns the result SEFAZ holds from an earlier try, or raises `ValidationError` before sending when SEFAZ holds nothing. `Nfce::Validator.late(tree, now)` tells it.
- What an NF-e references (NT 2026.002): from 14/12/2026 in production and 01/09/2026 in homologação, an exit note other than a complement or a return can't reference an NFC-e or a CF-e SAT (BA02-35, VC02-40, 679; a debit note of types 03 and 04 may on its items), nor a note for a sale a cupom fiscal covered an NFC-e (I08-180, 375). From 05/10/2026 none references a paper note, a rural producer's paper note or a cupom fiscal (BA03-10, BA10-10, BA20-30; 681, 682, 924).
- The manifest follows NT 2026.002 v1.11, which only moved I08-180, BA02-35 and VC02-40, and says which of its rules are left to SEFAZ.

## 0.18.1

- `Rates.pis_cofins_charged?` and `Rates.ipi_applies?` take an Integer as the year where ActiveSupport gives Integer#year (a Duration of so many years, which compared as later than any year): under Rails every note was taken as issued from 2027, its IPI zeroed and its PIS and COFINS flagged.

## 0.18.0

- 2027, by the issue year of `dhEmi` in its own offset (see the README's "2027"). `Rates::CBS_REFERENCE` takes the CBS reference rate of 2027 and 2028 once it applies, and `Rates.ibs_cbs` charges it less 0.1 point (LC 214/2025, art. 347). Until then a normal note of 2027 taxed in `gIBSCBS` must give `pCBS`: without it `issues` names the item ("alíquota de referência da CBS para 2027 não publicada"), `to_xml` raises `ValidationError`, and `Calculator.call` raises `DfeRb::Nfe::RateNotPublished`. The same goes for every rate after 2028.
- A classification taxed in `gTribRegular` gets zero main rates in 2027 and 2028 too, and a CBS with `gALCZFMCBS` gets zero (UB56-20).
- From 2027 `pIPI` from the TIPI is zero but on a product whose IPI the law keeps, marked `i.ipi ..., zfm_product: true` (ADCT art. 126, III, a; LC 214/2025, art. 454). `Rates.ipi_applies?(year, zfm_product:)` and `Rates.pis_cofins_charged?(year)` tell either by year.
- The validator flags PIS, COFINS or their ST charged on a normal note issued from 2027 (ADCT art. 126, II; LC 214/2025, art. 542), and an IBS/CBS rate that isn't the issue year's (UB18-10, UB37-10, UB56-10, UB56-20; rej. 1026, 1036, 1037), but on a return, the credit notes 03, 04 and 06 and a government purchase.

## 0.17.0

- The cClassTrib table follows IT 2025.002 v1.71 (production 30/10/2026): v1.70 added 000006, 200055, 200056, 400003, 400004 and 550026 to 550029, and v1.71 only rewrote texts and indicators. Revoked codes stay with their end (220001 to 220003 end on 01/01/2026). `Classification` gains `presumed_credit?` (ind_gCredPresOper), `nfe?`, `nfce?`, `model?` and `valid_on?`; `Tables.classification_list` lists them all.
- The cCredPres table of IT 2025.002 ships as `cred_pres.tsv`: `Tables.presumed_credit("04")` gives whether the credit is taken on the note or by event, deducted, which tax groups it requires or bars, the payment declaration, the models, the cClassTrib of the referenced note and each tax's days (`valid_on?(date, tax:)`).
- `DfeRb::Nfe::Validator` checks an item's `cClassTrib`: in the table and in force on the issue date (UB14-10, rej. 1023), under its CST (UB14-20, 1024), allowed on the note's model (UB14-25, 1025). It checks the operation's presumed credit (`gCredPresOper`) against both tables: the cClassTrib allows it (UB120-20, 1175), the `cCredPres` exists (UB122-10, 1055), the IBS and CBS groups are given as the code requires (UB123-10 to UB127-20), a used good's credit stays within `vProd` (UB125-10, UB129-10) and an amount in suspensive condition comes only with cCredPres 04, the CBS's from 2027 and the IBS's from 2033 (UB126-10, UB130-10). The rules on the tables' indicators apply to notes issued from 30/10/2026, when v1.71's took effect (`Tables::IBS_CBS_INDICATORS_SINCE`).
- `lib/dfe_rb/data/manifest.yml` lists every document the gem follows, with its version, the newest published, publication and production dates, where it's implemented and the SHA-256 of the file read, and what the gem is waiting for; a spec fails when a table or schema package has no row. CONTRIBUTING.md has the release checklist.
- `script/update_tables` writes `cred_pres.tsv` from the cCredPres `.xlsx` the SVRS portal lists, and takes `--only` and `--diff`; `rake tables:check` prints what the current IT 2025.002 tables would change, without writing.
- The IBS/CBS rules cite NT 2025.002 v1.53; UB12-10 is unchanged for notes issued before 2027.

## 0.16.0

- A distribution answer that refuses the certificate is `:certificate` (`certificate_refused?`): its own checks, 280 to 287, or a holder other than the one asked about, 593 and 472 at the NF-e's service, 491 and 492 at the MDF-e's. `DfeRb::Distribution.status(code)` tells what a cStat kept on its own means, as `Result#status` does.
- `TransportError#http_status` is the HTTP status of an answer that wasn't a SOAP one, and `certificate_refused?` tells a 403, SEFAZ refusing the client certificate at the TLS layer.

## 0.15.1

- `DfeRb::Mdfe::Validator` refuses a route (`infPercurso`) whose first state is the loading one (`UFIni`), whose last is the unloading one (`UFFim`), or that lists a state twice in a row (F90, rej. 663): SEFAZ rejects them, a trip within one state included.

## 0.15.0

- The EFD-Contribuições (PIS/Pasep and COFINS): `DfeRb::Efd::Contribuicoes::File` writes a period's file by the Guia Prático (versão 1.35), with the blocks 0, A, C, D, F, I, M, P, 1 and 9; `Layout` holds 0000 to 0500 (0110 and 0111, 0120 of a file without data, 0140 with its 0150, 0190 and 0200, 0900 of a late one), C010, C100, C170 and C175, M100 to M810 (M210 and M610 in the leiaute of 2019, with the base's adjustments) and 1100 and 1500; `Version.for` gives COD_VER 006 for 2020 to 2026 and refuses a period after PIS and COFINS end.
- `Note` books an NF-e's C100 and C170 or an NFC-e's C175 (`Analytic.c175`) with their PIS and COFINS; `Item` reads each contribution from the document, and `Item#contributions` books a credit or a CST without one. `Apuracao` works out a contribution's M210 (with M215 and M220), its credits' M100 (with M105 and M110, split by the month's revenue for CST 53 to 56), M200 with M205, M400 with M410 and the credits carried in 1100 (or the COFINS's registers). CST 05 goes in M210 as code 31, even at a zero rate. `Monophase.for` gives the group of table 4.3.10 an NCM falls in, with the CST and nature a reseller books it with; `Deadline.for` the day a month's file is due.
- The EFD's fields, records, Latin-1 text and file of blocks are shared by both files (`DfeRb::Efd::Field`, `Record`, `Latin1`, `File`); `IcmsIpi` keeps its names.

## 0.14.0

- The EFD ICMS/IPI (SPED Fiscal): `DfeRb::Efd::IcmsIpi::File` writes a period's file from its registers, in the order of the Guia Prático (Ato COTEPE/ICMS 44/2018), opening and closing every block and writing Block 9, in ISO-8859-1 with CR LF; `Layout` holds the fields of Blocks 0, B, C (C100, C101, C170, C190, C195, C197), D, E (E100 to E116, E200 to E250, E300 to E316, E500 to E520), G, H (H005, H010, H020), K, 1 (1010) and 9; `Version.for` the leiaute of a period, 2020 to 2026.
- `Note` reads an NF-e's or NFC-e's nfeProc as its informant books it: its participant (0150), C100 (reduced when canceled, without participant and the ST, IPI, PIS and COFINS of an NFC-e), C101, C170, and items whose `on_entry` turns the issuer's values into the recipient's (CFOP, ICMS credit, IPI and ST without credit in the goods' value, CST under its own view). `Analytic.c190` sums items by CST, CFOP and rate; `Apuracao` works out E110, E210, E310 and E520.

## 0.13.0

- NFC-e (modelo 65, layout 4.00): `DfeRb::Nfce::Client` builds, validates, signs and authorizes the consumer's note with the NF-e's builder and results (`build_invoice`, `sign`, `authorize`, `authorize!`, `consult`, `cancel`, `inutilize` of modelo 65), at the NFC-e's own authorizers: AM, GO, MG, MS, MT, PR, RS and SP have theirs, every other state uses the SVRS (BA, PE and MA included, unlike the NF-e). One note per request, answered synchronously (RV GAP03a-4, rej. 126). No carta de correção (784), EPEC or SVC (783): each says why.
- The QR code version 3 (NT 2025.001), with no CSC: `infNFeSupl` carries it and the `urlChave`, from each state's addresses on the Portal Nacional da NFC-e (`endpoints: {qr_code:, consult_url:}` overrides them). `result.qr_code` and `result.consult_url` (and the same on `SignedInvoice`) give what the DANFE NFC-e prints.
- Off-line contingency: `nfce.contingency :offline, since:, reason:` issues with `tpEmis` 9 and a QR code whose day, total and consumer are signed with the certificate (NT 2026.003 §4.3.2). `cancel_by_substitution(key, protocol:, replacement:, reason:)` registers evento 110112 (NT 2018.004) for a note an off-line one replaced, refusing locally a pair the rule rejects (911, 920).
- Defaults of a consumer sale: `mod` 65, `tpImp` 4, `indFinal` 1, `indPres` 1, `idDest` 1, `indIEDest` 9, and in homologação the first item described as RV I04-10 requires (373). `nfce.consumer` names the recipient, and an NFC-e may leave it out.
- The rules of modelo 65 (`DfeRb::Nfce::Validator`), each naming its RV and rejection: the CFOPs (I08-150 with 5.910, and each state's 5.949/5.403 of NT 2023.003) and the CST or CSOSN each goes with, the CST and CSOSN lists, a MEI's (N12a-81, -91), the groups an NFC-e can't carry, home delivery, the consumer's identification above R$ 10.000,00 (W16-40), freight and carrier, the payment methods it can't take and the card group of card and PIX payments (391), and the QR code's address, parameters and off-line signature (ZX02). Rules each state sets stay with SEFAZ.
- A raw unsigned NFC-e handed to `sign` gets its `infNFeSupl`; a signed one must carry it (394). `DfeRb::Nfe::Client` refuses an NFC-e and `DfeRb::Nfce::Client` an NF-e, each naming the other.
- For the NF-e too: series 920 to 969 from an issuer identified by CPF (RV B26-10, C02a-10), and a card payment's acquirer and authorization when integrated, its CNPJ and its brand (YA05-10, YA05-20, YA06-10).
- Verified live in SEFAZ MS homologação: NFC-e authorization, cancellation, inutilização, an off-line note and a cancellation by substitution; status on every NFC-e authorizer; and the NF-e lifecycle of a registered issuer. `spec/live/nfce_homologacao_spec.rb` keeps what it registers in `DFE_RB_LIVE_SAVE_DIR`.

## 0.12.0

- An item's presumed credits (`gCred`, NT 2019.001 v1.60): `presumed_credit code:, rate:, amount:` (or by position, `presumed_credit "SC850001", "3.00", "9.00"`) adds one `<gCred>` after `cBenef`, and `presumed_credits [...]` takes a list; the schema allows four per item. `vCredPresumido` is the issuer's to give: the layout sets no base for it. The state rules on the group and its code (RV I05g-10, I05h-10) are left to SEFAZ.

## 0.11.1

- `cests.tsv` reads the CONFAZ page's no-break spaces as spaces: 20 descriptions lose trailing spaces, and the remarks of the Anexo IV items they hid now date their wordings (03.015.00, 03.016.00, 03.021.xx and 03.022.xx have their history, and the revoked 03.016.00 is listed with the days it was in force).

## 0.11.0

- The CESTs of Conv. ICMS 142/2018 (Anexos II to XXVI), from the CONFAZ page: `DfeRb::Nfe::Tables.cest(code, on:)` gives a CEST in its wording of a day and `Tables.cests(on:, ncm:)` those in force, or those an NCM fits. A `Tables::Cest` has its NCM prefixes, description, `valid_from` and `valid_until` (the last day in force), `fits?(ncm)`, `valid_on?` and `catch_all?` for the "outros" items (01.999.00), which list no NCM. `script/update_tables` regenerates `cests.tsv` from the page (`--confaz`, downloaded when not given), keeping every wording with its days.

## 0.10.2

- Flag locally an NF-e item with ICMS-ST and no `CEST` (RV N23-10, rej. 806): CST 10, 30, 60, 70, CSOSN 201, 202, 203, 500, and CST 90 or CSOSN 900 with a `vICMSST`; not in the `ICMSPart` group nor in an NFC-e. `Validator::CEST_ST_CODES` and `CEST_ST_AMOUNT_CODES` list them.

## 0.10.1

- Fix `DfeRb::Mdfe::Distribution::Client` against the real service: the request goes in `<mdfeDadosMsg>` alone (wrapped in `<mdfeDistDFeInteresse>` it was rejected with 243), and the answer's `dhResp`, which comes without an offset, is read as UTC instead of raising `InvalidResponse`. `DfeRb::Mdfe::Endpoints::Endpoint` loses `request_wrapper`.
- The MDF-e live spec ran against SVRS homologação (status, consult, unclosed, authorization, the four events, distribution, and the authorize/close/cancel lifecycle). It numbers its manifests per run, cancels the one its protocol check gets authorized, and keeps the registered XML in `DFE_RB_LIVE_SAVE_DIR`.

## 0.10.0

- MDF-e (modelo 58, layout 3.00, MOC 3.00b and NTs up to 2026.001): `DfeRb::Mdfe::Client` builds, validates, signs and authorizes a manifest (`build_manifest`, `sign`, `authorize`, `authorize!`), consults it (`consult`), lists the issuer's manifests still open (`unclosed`) and registers its events: `cancel` (110111), `close` (110112), `add_driver` (110114) and `add_documents` (110115). A lost answer or a duplicate report is resolved by looking the key up, as for the NF-e.
- `DfeRb::Mdfe::Manifest` is filled like an invoice. The road modal has English names (`road`, `vehicle`, `trailer`, `driver`, `owner`, `rntrc`, `ciot`, `toll_voucher`, `contractor`, `freight_payment`); the air, water and rail modals are filled by tag and validated against their own schemas. `load_at`, `unload_at` and `route` take cities by IBGE code or by name and state. The key, the modal, `UFIni`/`UFFim`, the document counts, `tpTransp`, the contractor and the QR code are derived.
- Local MDF-e rules of MOC Anexo I §2.2, each naming its rule and rejection: cities, issuer type against documents, document keys, totals, carregamento posterior, the road and ANTT groups, the route's borders (F90), insurance, full load, the QR code, and the CIOT of NT 2026.001 from 21/09/2026 in homologação and 23/11/2026 in production.
- Off-line contingency: `mdfe.contingency` issues with `tpEmis` 2 and a QR code signed with the certificate (MOC 9.2.2); the same signed manifest is authorized later.
- `DfeRb::Mdfe::Distribution::Client` (`MDFeDistribuicaoDFe`, NT 2015.002): `distribute(after:)` and `fetch_nsu`, with typed `ManifestDocument` and `EventDocument`.
- More of what isn't particular to the NF-e moves to the top level: `DfeRb::Scope` and `DfeRb::NameIndex` (given a document's vocabulary), `DfeRb::Document`, `DfeRb::Response`, `DfeRb::Cities`, `DfeRb::Xsd` and `DfeRb::Distribution` (`Reader`, `Response`, `Result`, `InvalidResponse`). Their `DfeRb::Nfe` namesakes stay and the NF-e XML is byte for byte what it was. `NameIndex.for` and `DfeRb::Scope.new` take the vocabulary; `lib/dfe_rb/nfe/data/municipalities.tsv` is now `lib/dfe_rb/data/municipalities.tsv`.
- Raw MDF-e XML handed to `sign` is held to more of what SEFAZ checks: the `Id` and `cDV` against the fields that compose the key (F03, rej. 227; F05, rej. 253), the modal's group against `ide/modal` (F07, rej. 580), no namespace prefixes (C04, rej. 404) and, in contingency, the QR code's `sign` against the certificate that signs the manifest (F119, rej. 496).
- A listed CT-e, NF-e or MDF-e key is also refused for a document number or emission type of zero, an unknown state, an invalid issuer, and a year and month more than six months old (NT 2024.001, rej. 518, 519, 520).
- An MDF-e event names its author by the key's series (920 to 969 is a person's CPF), so a CNPJ starting with `000` is no longer sent as a CPF. `DfeRb::Mdfe::AccessKey#person?` and `#issuer_id` say which.
- `authorize` raises `DfeRb::Mdfe::Conflict` when SEFAZ's protocol is about another key, or authorizes a digest other than the one sent.
- `sign` refuses a certificate of the other kind than the issuer (an e-CPF for a CNPJ issuer and the reverse), for the NF-e too. A certificate that names no one is still left for SEFAZ to judge.
- The events of a `consult` keep their namespaces in `EventSummary#xml`, for the NF-e too, so a `procEventoMDFe` or `procEventoNFe` read from it validates and its signature verifies.
- `DfeRb::Schema.new` reads a root declared as a global element (`element:`), under a `path:` of its own.

## 0.9.0

- What isn't particular to the NF-e moves to the top level, so another DF-e can use it: `DfeRb::States`, `DfeRb::AccessKey`, `DfeRb::Signature`, `DfeRb::Schema`, `DfeRb::XmlWriter` and `DfeRb::Formatter`. Their `DfeRb::Nfe` namesakes stay, with the NF-e's defaults, and the XML written and signed is byte for byte what it was.
- `DfeRb::AccessKey.build` takes the `model:` (58 for an MDF-e) and `#id` gives the Id of that model's signed element (`MDFe...`); `DfeRb::Nfe::AccessKey` still defaults to 55.
- `DfeRb::Signature.sign(xml, certificate, namespace:, container:, signed:)` signs a document of any namespace. `DfeRb::Nfe::Signature.sign`, which took the container as an XPath, is gone: use `sign_nfe`, `sign_event`, `sign_inutilization` or the top-level `sign`.
- `DfeRb::Schema.new(directory:, files:, type:, tag:)` reads any layout, and `DfeRb::XmlWriter.new(schema, namespace:)` writes it.
- An endpoint may name the element its payload goes in with `request_tag` (`nfeDadosMsg` otherwise), and `Transport.envelope` takes it as `tag:`.

## 0.8.3

- Flag locally an item with `indEscala` N and no `CNPJFab` (RV I05e-10, rej. 879) and a `CNPJFab` with wrong check digits (RV I05e-20, rej. 489).
- `DfeRb::Nfe::Signature` signs with Nokogiri and OpenSSL directly, and the vendored `signer` 1.9.0 (`DfeRb::Signer`) is removed. The signed XML is byte for byte what it was. Code that called `DfeRb::Signer` itself has to move to `Signature.sign_nfe`, `sign_event` or `sign_inutilization`.

## 0.8.2

- IBS/CBS follows the schedule NT 2025.002 v1.51 left. The NT struck the dates of the production rejection (03/08/2026 for regime normal, 04/01/2027 for the Simples Nacional and the MEI) out of RV UB12-10, which is now "implementação futura" there. A regime normal note without the group is still flagged in production from 01/01/2026, as the law's requirement and no longer as rejection 1115. Homologação keeps its rejection since 01/07/2026. Nothing is asked of the Simples Nacional and the MEI, whose rules an NT has yet to bring. `Validator::IBS_CBS_SINCE` replaces `IBS_CBS_NORMAL_SINCE` and `IBS_CBS_SIMPLES_SINCE`.

## 0.8.1

- A lost authorization answer whose lookup by key fails too raises the first error, which says the note may have been processed. The lookup's own failure (such as a refused connection, "certainly not processed") used to replace it, and an application deciding from `maybe_processed?` whether a number can be reused would get the wrong answer.

## 0.8.0

- SVC contingency (Anexo III): `nfe.contingency :svc, since:, reason:` issues a note for the issuer's SEFAZ Virtual de Contingência (`tpEmis` 6 for the SVC-AN, 7 for the SVC-RS, from `States.contingency`), and `authorize`, `resume`, `consult` and `cancel` go to the SVC for such a note. `client.status(contingency: true)` tells whether the state has its SVC active (`online?`, `deactivating?`, `disabled?`). `via: :home` or `:contingency` picks the authorizer on `consult`, `cancel` and `correct`; a carta de correção goes to the state's own by default, as the SVC takes none.
- EPEC (evento 110140, NT 2014.001 v1.41): `client.epec(signed)` registers at the Ambiente Nacional the summary of a note issued with `nfe.contingency :epec`; `client.prepare_epec` returns the signed event to store first. Refused locally for a note that isn't `tpEmis` 4 and for issuers of PR and PB (Ajuste SINIEF 25/2026).
- Consulta cadastro (`NfeConsultaCadastro`, MOC 5.6): `client.taxpayers(uf:, cnpj:)` (or `cpf:`, `ie:`) returns the registrations of a taxpayer in a state's ICMS cadastro: IE, situation, NF-e accreditation, name, regime, CNAE, dates and address. `Endpoints.registry?(uf)` tells whether the state has the service; the others raise `DfeRb::Nfe::Unsupported`.
- Flag locally what a note in contingency must and must not say: `dhCont` and `xJust` (RVs B28-10, B28-20), a contingency that starts after the note, the wrong SVC for the issuer's state (B22-60) and off-line contingency without the DANFE Simplificado Tipo 2 (B22-10).

## 0.7.0

- Derive the bases an item's own values fix, once the rate is given: ICMS `vBC` (the operation value, with the IPI for a final consumer, less `pRedBC`; `modBC` 3), `vBCFCP`, `vBCFCPST`, the DIFAL's `vBCUFDest` and `vBCFCPUFDest`, the IPI's `vBC`, PIS and COFINS `vBC` (without the item's own ICMS) and `vCredICMSSN` from `pCredSN`.
- Derive `vBCST` from a given `pMVAST` (and `pRedBCST`): (operation value + IPI) x (1 + MVA), Conv. ICMS 142/2018, with `modBCST` 4. It used to be left to the issuer; a state that composes its base otherwise still gives `st_base`.
- An interstate item with CST 00, 10, 20 or 70 takes the rate the law fixes without a base being given.
- `nfe.freight`, `nfe.insurance`, `nfe.discount` and `nfe.other_expenses` spread an invoice-level amount over the items by value, to the cent, before the taxes are computed (`DfeRb::Nfe::Apportion`).
- `DfeRb::Nfe::Rates.pis_cofins(regime)` and `Rates.simples_icms_credit(revenue_12m:, annex:)`, the `pCredSN` of LC 123/2006.
- IBS/CBS is required in production since 03/08/2026 for regime normal and since 04/01/2027 for the Simples Nacional and the MEI (NT 2025.002 v1.51, RV UB12-10). Production used to be treated as not started, so a note SEFAZ rejects with 1115 passed local validation.
- `tPag` 05 and 17 are accepted from the table's start, not from 01/07/2024: IT 2024.002 only renamed them (Cartão da Loja, PIX Dinâmico), and a note issued before that day with either was flagged.

## 0.6.0

- Ship the TIPI's IPI rates (Decreto 11.158/2022 and its updates), looked up with `DfeRb::Nfe::Tables.ipi_rate(ncm, ex)` and listed with `Tables.ipi_rates`. `script/update_tables --tipi Tipi.xlsx` regenerates them from the Receita Federal's spreadsheet.
- Derive `pIPI` from the TIPI line of the item's `NCM` and `EXTIPI` when `IPITrib` has a base and no rate, on a normal operation (`finNFe` 1). An NT line, an NCM the TIPI lacks and a per-unit IPI get none.
- Ship the payment methods (`tPag`, IT 2024.002 v1.11, with the day each code starts) and the card brands (`tBand`): `Tables.payment_method`, `Tables.payment_methods`, `Tables.card_brands`.
- Flag a `tPag` that isn't in the table or isn't accepted yet on the issue date.
- `kind: :automatic_pix` (23) and `:book_transfer` (24).
- `DfeRb::Nfe::Rates.adjusted_mva(mva, interstate:, internal:)`: the ST margin adjusted for the interstate rate (Conv. ICMS 142/2018). `vBCST` is still yours to give.

## 0.5.0

- Check every item's CFOP against the CFOP table before sending: unknown, out of force or not for NF-e (I08-04, rej. 770); a return or a credit note of type 03/06 without a devolução CFOP, accepting 1949/2949 on any of them and 5949/6949 for natural gas (I08-140 per NT 2026.009, rej. 327); a MEI's return outside its six CFOPs (I08-141, rej. 1179); an issuer without IE outside the `indExcIBSCBS` CFOPs (I08-191, rej. 159).
- Require `icms_destination` (DIFAL) on an interstate sale to a non-contributor final consumer, with every NA01-20 exception (retorno and remessa CFOPs, 6552/6922/6929, `ICMSPart`, exempt or untaxed ICMS, Simples Nacional, delivery in the issuer's state, non-petroleum fuels, returns of pre-2016 notes referenced in `NFref` or the item's `DFeReferenciado`, production notes issued before 01/07/2016...) (rej. 694).
- Require the `comb` group on a fuel CFOP (LA01-20, rej. 660) and a transport CFOP in `retTransp` (X16-10, rej. 722).
- CFOP messages name the CFOP's title: `6916 (Retorno de mercadoria ou bem recebido para conserto…)`.
- Open RC2-40 `.pfx` files on precompiled Rubies (mise, rv...), whose bundled OpenSSL looks for the legacy provider in the build machine's path: the provider is retried from the system's OpenSSL 3 modules directory.
- Derive `tpNF` 0 (entry) when every item has an entry CFOP (`1102`) or the note is a credit note, 1 on a debit note whatever its CFOPs, and `finNFe` 5/6 from `credit_note_type`/`debit_note_type` (RV I08-10, B25-110, B25-120, B25.1-10, B25.2-10). Both used to default to an exit note of purpose 1, which SEFAZ rejects.
- Flag a credit note that isn't an entry (B25-110, rej. 1161) and a debit note that isn't an exit (B25-120, rej. 1162).
- Flag a devolução CFOP (`indDevol`) on a note that isn't a return, a complement or a credit note of type 03/04/06 (RV I08-144, rej. 328), telling you to set `purpose :return`.
- `DfeRb::Nfe::Tables.cfops` lists the CFOP table, optionally `matching:` title words (case and accents ignored) and a code prefix; `Tables.cfop` also takes `"5.102"` and `5102`.
- A `Cfop` tells its direction (`entry?`, `exit?`), `scope` (`:internal`, `:interstate`, `:foreign`) and `valid_on?(date)`, up to but not including its end date (IT 2023.002).
- README documents the official tables and maps each CFOP method to its IT 2023.002 indicator.
- Leave the interstate ICMS rates (`pICMS`, `pICMSInter`) to the issuer on an entry note, whose goods don't leave the issuer's state, and on an item with a retorno or anulação CFOP, even on a normal note: it carries the rates of the operation it refers to (RV N16-04, N16-20, NA09-30). A retorno also leaves `pICMSInterPart`, which follows the referenced note's year (NA11-10); an anulação still gets this year's. An entry from GO into SP used to get SP's outbound 7%, and `6916` this year's rates. IBS/CBS standard rates are still filled, as their rules have no such exception.
- Ship the CFOP table of IT 2023.002 (validity, the nine indicators and the title), looked up with `DfeRb::Nfe::Tables.cfop`.
- `script/update_tables` takes `--ibge`, `--svrs` and `--cfop` flags; `--cfop` regenerates `cfop.tsv` from the Portal Nacional's `.xlsx`.

## 0.4.2

- Fill the interstate ICMS rate, the DIFAL rates and the IBS/CBS standard rates only on a normal operation (`finNFe` 1); a return derived 12% where the original sale was taxed at 7%.
- Stop deriving `vBCST`: how discounts and charges enter the ST base is state law. `vICMSST` is still derived from a given `vBCST`.
- Classifications taxed in `gTribRegular` (e.g. 550001, suspension) get zero main IBS/CBS rates, and a deferral CST (510) gets no amounts until `gDif` is given; both used to get ordinary rates and full amounts. The shipped cClassTrib table now keeps `ind_gDif` and `ind_gTribRegular`, and `script/update_tables` follows the SVRS page's new address.
- Validate `gTribRegular` (rej. 1065, 1114), `gDif` (rej. 1029/1030, 1044/1083, 1061/1090) and zero main rates under regular taxation (rej. 1026, 1036, 1037).
- Compute from operands as the XML prints them (amounts with 2 places, rates and quantities with 4), so an amount always agrees with its printed base and rate.
- README lists the inputs that are state law and never derived; the live checks take the internal ICMS rate from `DFE_RB_LIVE_ICMS_RATE`.
- Validation compares against the expected amount rounded to cents, skips amounts the gem can't compute (IS with `adRemIS`), and takes the issue year from `dhEmi`'s own offset (a note issued on 31/12 evening was checked as the next year's).

## 0.4.1

- Write a derived `pICMSInter` as the schema's enumeration (`"12.00"`, not `"12"`); interstate DIFAL notes failed schema validation.
- Live homologação checks for invoices built from derived values (internal sale and interstate DIFAL), verified against SEFAZ-MS.

## 0.4.0

- Derive every field whose value is deterministic, keeping whatever is given explicitly:
  - per-item tax amounts from base × rate: ICMS, FCP, CST 51 deferral, ST by margin, IPI, PIS/COFINS, DIFAL, IS, and IBS/CBS (base, deferral, effective rate, amounts)
  - `vItem`, `vNFTot` and `ISTot`
  - the interstate ICMS rate, the DIFAL partition and the IBS/CBS standard rates of the issue year
  - the IBS/CBS CST and rate reduction from `cClassTrib`
  - IBGE city names and codes
  - 3-digit CFOPs completed to fit the operation
  - single-payment and billing amounts, and installment numbers
- `technical_contact:` on `Client` and `Invoice` fills `infRespTec` and computes `hashCSRT` from the CSRT.
- Ship the IBGE municipality and cClassTrib tables, with `script/update_tables` to refresh them.
- Validate supplied FCP, DIFAL, IS, IBS/CBS amounts, effective rates, `vItem`, `vNFTot` and `hashCSRT` against the values SEFAZ recomputes.

- Fix the national homologação host for distribution and manifestation: `hom1.nfe.fazenda.gov.br` (`hom.` answers 404).
- Read manifestation answers from AN's `<nfeRecepcaoEventoNFResult>` body; every manifestation raised `TransportError` before.
- Live lifecycle check covers regime normal issuers (ICMS 00 plus IBS/CBS), sends `infRespTec` and the recipient IE, and is verified end to end against SEFAZ-MS homologação.

## 0.3.0

- Replace the distribution/awareness PoC with `DfeRb::Nfe::Distribution::Client`: sequential distribution, targeted NSU/key queries, and all four explicit recipient manifestation types. Defaults to homologação and the certificate's identity; accepts CPF and numeric/alphanumeric CNPJ, branch identities, national endpoint overrides, and the shared injectable transport.
- Immutable distribution results with cursor/cooldown guidance and typed document metadata. The exact decoded XML is kept for summaries, complete invoices, arbitrary distributed events, historic layouts, and unknown document types. Strict, bounded Base64/Gzip/XML decoding raises contextual `InvalidResponse` rather than silently losing a document.
- Portable `SignedManifestation` objects with restoration, local validation and signature/author verification; batches of up to 20 events, matched responses in input order, sequence 2 for conclusive types, typed registration/duplicate/rejection results, and archival `procEventoNFe`.
- Add the national distribution SOAP wrapper/result contract to `DfeRb::Transport`, bundle current distribution and generic event schemas, and add opt-in homologação contract checks.
- **Breaking:** remove `DfeRb::Dfe`, `DfeRb::Manifest`, their sample SOAP templates, Savon and its logging configuration helpers. Applications own cursor persistence, scheduling, cross-process quota coordination, and explicit manifestation decisions; no automatic queries or manifestations are added.
- `DfeRb::Certificate.tax_id_of(x509)` reads the holder identity of a public signing certificate without its private key.

## 0.2.0

- **NF-e emission (modelo 55, layout 4.00)** in production and homologacao: `DfeRb::Nfe::Client` with `status`, `sign`, `authorize` (synchronous single note or asynchronous lot of up to 50, with receipt polling), `consult`, `cancel` (110111), `correct` (CC-e 110110) and `inutilize`, plus `raw` for anything else.
- Invoice builder (`DfeRb::Nfe::Invoice`): readable English names with the official tag names (also snake_case) as aliases; input by block, hash or keywords. Defaults and derived fields (access key, `idDest`, `indIEDest`, totals, IBS/CBS totals, change, homologacao recipient name). The layout is read from the official XSD, so every field of NF-e 4.00 is reachable, including IBS/CBS (Reforma Tributaria).
- Local validation before sending: value formats, the official XSD (bundled `PL_010f_v1.04`) and unambiguous business rules from Anexo I and the NTs. `strict: false` skips the business rules.
- Lost or ambiguous answers (timeouts, duplicate rejections 204/539) are resolved by consulting the key and adopting the stored protocol when the document is the same.
- `nfeProc`, `procEventoNFe` and `ProcInutNFe` are assembled from the exact signed bytes.
- `DfeRb::Certificate` (PKCS#12/PEM, CNPJ/CPF from the ICP-Brasil extension, CA chain, RC2-40 files via the OpenSSL legacy provider) and `DfeRb::TaxId` (numeric and alphanumeric CNPJ, CPF).
- `DfeRb::Transport`: mutual-TLS SOAP 1.2 over `Net::HTTP` without WSDL downloads, with timeouts and log filtering.
- The vendored `DfeRb::Signer` gained `x509_certificate:` and `enveloped_first:` signing options (defaults unchanged).

## 0.1.0

- Extracted from `nfe-archiver-ruby`'s `vendor/nfe_services`: `DfeRb::Dfe` (NFeDistribuicaoDFe) and `DfeRb::Manifest` (NFeRecepcaoEvento4 awareness events).
- Bundles the NF-e-patched `signer` 1.9.0 as `DfeRb::Signer`.

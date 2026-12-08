require "nokogiri"

# One invoice with an out-of-scope line (category O, VATEX-SA-OOS) next to a
# standard-rated line (category S).
describe "KSA out of scope (O) lines next to standard rated (S) lines" do
  def ubl_invoice_schema
    xsd = File.expand_path("../../../../einvoicing-sdk/Data/Schemas/xsds/UBL2.1/xsd/maindoc/UBL-Invoice-2.1.xsd", __dir__)
    Nokogiri::XML::Schema.from_document(Nokogiri::XML(File.read(xsd), xsd))
  end

  let(:out_of_scope) do
    ZATCA::UBL::CommonAggregateComponents::TaxCategory.new(
      id: "O",
      tax_percent: "0.00",
      tax_exemption_reason_code: "VATEX-SA-OOS",
      tax_exemption_reason: "Outside the scope of VAT"
    )
  end

  let(:standard) { ZATCA::UBL::CommonAggregateComponents::TaxCategory.new(id: "S", tax_percent: "15.00") }

  let(:party) do
    ZATCA::UBL::CommonAggregateComponents::Party.new(
      party_identification: ZATCA::UBL::CommonAggregateComponents::PartyIdentification.new(id: "1010010000", scheme_id: "CRN"),
      postal_address: ZATCA::UBL::CommonAggregateComponents::PostalAddress.new(
        street_name: "Prince Sultan",
        building_number: "2322",
        plot_identification: "0000",
        city_subdivision_name: "Al-Murabba",
        city_name: "Riyadh",
        postal_zone: "12345",
        country_subentity: "Riyadh"
      ),
      party_tax_scheme: ZATCA::UBL::CommonAggregateComponents::PartyTaxScheme.new(company_id: "399999999900003"),
      party_legal_entity: ZATCA::UBL::CommonAggregateComponents::PartyLegalEntity.new(registration_name: "Seller")
    )
  end

  def line(name:, amount:, vat:, category:, percent:)
    ZATCA::UBL::CommonAggregateComponents::InvoiceLine.new(
      invoiced_quantity: "1",
      invoiced_quantity_unit_code: "PCE",
      line_extension_amount: amount,
      tax_total: ZATCA::UBL::CommonAggregateComponents::TaxTotal.new(tax_amount: vat, rounding_amount: format("%.2f", amount.to_d + vat.to_d)),
      item: ZATCA::UBL::CommonAggregateComponents::Item.new(name: name, classified_tax_category: ZATCA::UBL::CommonAggregateComponents::ClassifiedTaxCategory.new(id: category, percent: percent)),
      price: ZATCA::UBL::CommonAggregateComponents::Price.new(price_amount: amount)
    )
  end

  let(:invoice) do
    ZATCA::UBL::Invoice.new(
      id: "100",
      uuid: "8e6000cf-1a98-4174-b3e7-b5d5954bc10d",
      issue_date: "2026-12-08",
      issue_time: "12:00:00",
      subtype: "0100000",
      type: ZATCA::UBL::Invoice::TYPES[:credit],
      billing_reference: "99",
      instruction_note: "Customer return",
      invoice_counter_value: "2",
      previous_invoice_hash: "NWZlY2ViNjZmZmM4NmYzOGQ5NTI3ODZjNmQ2OTZjNzljMmRiYzIzOWRkNGU5MWI0NjcyOWQ3M2EyN2ZiNTdlOQ==",
      accounting_supplier_party: party,
      accounting_customer_party: party,
      delivery: ZATCA::UBL::CommonAggregateComponents::Delivery.new(actual_delivery_date: "2026-12-08"),
      payment_means_code: ZATCA::UBL::Invoice::PAYMENT_MEANS[:credit],
      tax_totals: [
        ZATCA::UBL::CommonAggregateComponents::TaxTotal.new(
          tax_amount: "1.50",
          tax_subtotals: [
            {taxable_amount: "100.00", tax_amount: "0.00", tax_category: out_of_scope},
            {taxable_amount: "10.00", tax_amount: "1.50", tax_category: standard}
          ]
        ),
        ZATCA::UBL::CommonAggregateComponents::TaxTotal.new(tax_amount: "1.50")
      ],
      legal_monetary_total: ZATCA::UBL::CommonAggregateComponents::LegalMonetaryTotal.new(
        line_extension_amount: "110.00",
        tax_exclusive_amount: "110.00",
        tax_inclusive_amount: "111.50",
        allowance_total_amount: "0.00",
        prepaid_amount: "0.00",
        payable_rounding_amount: "0.01",
        payable_amount: "111.51"
      ),
      invoice_lines: [
        line(name: "Out-of-scope item", amount: "100.00", vat: "0.00", category: "O", percent: "0.00"),
        line(name: "Standard-rated service", amount: "10.00", vat: "1.50", category: "S", percent: "15.00")
      ]
    )
  end

  let(:document) { Nokogiri::XML(invoice.generate_xml(canonicalized: false)) }

  it "validates against the UBL 2.1 invoice schema" do
    expect(ubl_invoice_schema.validate(document).map(&:message)).to eq([])
  end

  it "keeps a line discount schema-valid" do
    discounted = ZATCA::UBL::CommonAggregateComponents::InvoiceLine.new(
      invoiced_quantity: "2",
      invoiced_quantity_unit_code: "PCE",
      line_extension_amount: "18.00",
      allowance_charge: ZATCA::UBL::CommonAggregateComponents::AllowanceCharge.new(
        charge_indicator: false, allowance_charge_reason: "discount", amount: "2.00", add_tax_category: false, add_id: false
      ),
      tax_total: ZATCA::UBL::CommonAggregateComponents::TaxTotal.new(tax_amount: "2.70", rounding_amount: "20.70"),
      item: ZATCA::UBL::CommonAggregateComponents::Item.new(name: "Sample product", classified_tax_category: ZATCA::UBL::CommonAggregateComponents::ClassifiedTaxCategory.new(id: "S", percent: "15.00")),
      price: ZATCA::UBL::CommonAggregateComponents::Price.new(price_amount: "10.00")
    )
    xml = Nokogiri::XML(invoice.tap { |doc| doc.invoice_lines << discounted }.generate_xml(canonicalized: false))
    line = xml.xpath("//cac:InvoiceLine").last

    expect(line.elements.map(&:name)).to eq(%w[ID InvoicedQuantity LineExtensionAmount AllowanceCharge TaxTotal Item Price])
    expect(ubl_invoice_schema.validate(xml).map(&:message)).to eq([])
  end

  it "puts the exemption reason code and text after the rate" do
    category = document.at_xpath("//cac:TaxSubtotal/cac:TaxCategory[cbc:ID='O']")

    expect(category.elements.map(&:name)).to eq(%w[ID Percent TaxExemptionReasonCode TaxExemptionReason TaxScheme])
    expect(category.at_xpath("cbc:TaxExemptionReasonCode").text).to eq("VATEX-SA-OOS")
    expect(category.at_xpath("cbc:TaxExemptionReason").text).to eq("Outside the scope of VAT")
  end

  it "has one subtotal per tax category in the one tax total with subtotals" do
    totals = document.xpath("/xmlns:Invoice/cac:TaxTotal")
    subtotals = totals.flat_map { |total| total.xpath("cac:TaxSubtotal").to_a }

    expect(totals.size).to eq(2)
    expect(totals.count { |total| total.at_xpath("cac:TaxSubtotal") }).to eq(1)
    expect(subtotals.map { |subtotal| subtotal.at_xpath("cac:TaxCategory/cbc:ID").text }).to eq(%w[O S])
    expect(subtotals.map { |subtotal| subtotal.at_xpath("cbc:TaxAmount").text }).to eq(%w[0.00 1.50])
  end

  it "writes the payable rounding amount before the payable amount" do
    total = document.at_xpath("//cac:LegalMonetaryTotal")

    expect(total.elements.map(&:name).last(2)).to eq(%w[PayableRoundingAmount PayableAmount])
    expect(total.at_xpath("cbc:PayableRoundingAmount").text).to eq("0.01")
  end

  it "references the corrected invoice and the reason on a credit note" do
    expect(document.at_xpath("//cbc:InvoiceTypeCode").text).to eq("381")
    expect(document.at_xpath("//cac:BillingReference/cac:InvoiceDocumentReference/cbc:ID").text).to eq("99")
    expect(document.at_xpath("//cac:PaymentMeans/cbc:InstructionNote").text).to eq("Customer return")
  end

  it "accepts no tax subtotals and reports a missing subtotal key" do
    tax_total = ZATCA::UBL::CommonAggregateComponents::TaxTotal
    expect(tax_total.new(tax_amount: "0.00", tax_subtotals: nil).tax_subtotal_elements).to eq([])
    expect { tax_total.new(tax_amount: "1.50", tax_subtotals: [{taxable_amount: "10.00", tax_category: standard}]).tax_subtotal_elements }
      .to raise_error(KeyError, /tax_amount/)
  end
end

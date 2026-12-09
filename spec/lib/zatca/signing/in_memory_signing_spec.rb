# Keys and certificates held in memory (e.g. decrypted from a database) sign
# and build CSRs exactly like files on disk, without writing anything.
describe "Signing with in-memory keys" do
  let(:private_key_pem) { File.read(private_key_fixtures_path("private_key.pem")) }
  let(:certificate_pem) { read_certificate("certificate.pem") }

  it "signs an invoice from PEM strings like it does from files" do
    from_files = construct_unsigned_simplified_invoice
    from_files.sign(
      private_key_path: private_key_fixtures_path("private_key.pem"),
      certificate_path: certificate_path("certificate.pem"),
      signing_time: "2022-09-15T00:41:21"
    )

    from_memory = construct_unsigned_simplified_invoice
    from_memory.sign(private_key: private_key_pem, certificate: certificate_pem, signing_time: "2022-09-15T00:41:21")

    # ECDSA signatures are randomized, so compare everything else and verify
    # the signature against the certificate's public key.
    strip = ->(xml) { xml.gsub(/<ds:SignatureValue>.*?<\/ds:SignatureValue>/m, "") }
    expect(strip.call(from_memory.generate_xml)).to eq(strip.call(from_files.generate_xml))

    public_key = OpenSSL::X509::Certificate.new(certificate_pem).public_key
    invoice_hash = ZATCA::Hashing.generate_hashes(from_memory.generate_unsigned_xml(canonicalized: true))[:hash]
    # ZATCA signs the hash's raw bytes (SHA256withECDSA), as its SDK does.
    expect(public_key.verify(OpenSSL::Digest.new("SHA256"), from_memory.signed_hash_bytes, invoice_hash)).to be(true)
  end

  it "accepts an OpenSSL certificate" do
    parsed = ZATCA::Signing::Certificate.parse(OpenSSL::X509::Certificate.new(certificate_pem))

    expect(parsed.serial_number).to eq(ZATCA::Signing::Certificate.read_certificate(certificate_path("certificate.pem")).serial_number)
  end

  describe ZATCA::Signing::CSR do
    let(:csr_options) do
      {
        common_name: "EGS1-886431145",
        organization_identifier: "399999999900003",
        organization_name: "Example Company",
        organization_unit: "Riyadh Branch",
        address: "RRRD2929",
        business_category: "Retail",
        egs_solution_name: "Example",
        egs_model: "1",
        egs_serial_number: "1"
      }
    end

    def describe_request(pem)
      request = OpenSSL::X509::Request.new(pem)
      extensions = request.attributes.find { |attribute| attribute.oid == "extReq" }.value.value.first.value
      {
        subject: request.subject.to_a.map { |name, value, _type| [name, value] }.sort,
        extensions: extensions.map { |extension| OpenSSL::X509::Extension.new(extension) }.map { |ext| [ext.oid, ext.value] }.sort,
        signed_by_key: request.verify(request.public_key)
      }
    end

    it "builds the same request in memory as with the openssl command" do
      key = OpenSSL::PKey::EC.generate("secp256k1")
      key_file = Tempfile.new(["key", ".pem"])
      key_file.write(key.to_pem)
      key_file.close

      from_command = described_class.new(csr_options: csr_options, mode: :sandbox, private_key_path: key_file.path).generate
      from_memory = described_class.new(csr_options: csr_options, mode: :sandbox, private_key: key.to_pem).generate

      expect(describe_request(from_memory)).to eq(describe_request(from_command))
      expect(describe_request(from_memory)[:extensions].to_h["1.3.6.1.4.1.311.20.2"]).to include("TSTZATCA-Code-Signing")
      expect(OpenSSL::X509::Request.new(from_memory).public_key.public_key.to_bn).to eq(key.public_key.to_bn)
    ensure
      key_file&.unlink
    end

    it "keeps Arabic text and config metacharacters in the directory name exactly" do
      key = OpenSSL::PKey::EC.generate("secp256k1")
      address = "الرياض #12 $HOME"
      pem = described_class.new(csr_options: csr_options.merge(address: address), private_key: key).generate

      request = OpenSSL::X509::Request.new(pem)
      extensions = request.attributes.find { |attribute| attribute.oid == "extReq" }.value.value.first.value
      alt_name = extensions.map { |extension| OpenSSL::X509::Extension.new(extension) }.find { |ext| ext.oid == "subjectAltName" }
      alt_name_value = OpenSSL::ASN1.decode(alt_name.to_der).value.last.value
      directory = OpenSSL::X509::Name.new(OpenSSL::ASN1.decode(alt_name_value).value.first.value.first.to_der)

      expect(directory.to_a.map { |name, value, _type| [name, value.dup.force_encoding(Encoding::UTF_8)] }.to_h["registeredAddress"]).to eq(address)
    end

    it "writes no files when given a key" do
      key = OpenSSL::PKey::EC.generate("secp256k1")

      expect(File).not_to receive(:write)
      described_class.new(csr_options: csr_options, private_key: key).generate
    end
  end

  describe "ZATCA::UBL::Invoice#sign" do
    it "asks for a key and a certificate instead of failing on a nil path" do
      invoice = ZATCA::UBL::Invoice.allocate

      expect { invoice.sign(certificate: "x") }.to raise_error(ArgumentError, /private_key/)
      expect { invoice.sign(private_key: "x") }.to raise_error(ArgumentError, /certificate/)
    end
  end
end

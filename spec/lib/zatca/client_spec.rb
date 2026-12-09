require "webmock/rspec"
require "httpx/adapters/webmock"

describe ZATCA::Client do
  let(:client) { described_class.new(username: "token", password: "secret", environment: :sandbox) }
  let(:url) { "#{ZATCA::Client::SANDBOX_BASE_URL}/invoices/clearance/single" }

  around do |example|
    VCR.turned_off do
      WebMock.disable_net_connect!
      example.run
    ensure
      WebMock.allow_net_connect!
    end
  end

  it "sends basic auth and parses JSON that declares a charset" do
    stub_request(:post, url)
      .with(basic_auth: %w[token secret], headers: {"Accept-Version" => "V2", "Clearance-Status" => "1"})
      .to_return(status: 200, body: JSON.generate({clearanceStatus: "CLEARED"}), headers: {"Content-Type" => "application/json; charset=utf-8"})

    response = client.clear_invoice(uuid: "u", invoice_hash: "h", invoice: "x", cleared: true)

    expect(response).to eq("clearanceStatus" => "CLEARED")
  end

  it "applies optional HTTPX timeouts" do
    client = described_class.new(username: "token", password: "secret", environment: :sandbox, timeout: {connect_timeout: 5})
    stub_request(:post, url).to_return(status: 200, body: JSON.generate({clearanceStatus: "CLEARED"}), headers: {"Content-Type" => "Application/JSON"})
    timeouts = []
    allow_any_instance_of(HTTPX::Session).to receive(:with).and_wrap_original do |method, *args, **options|
      timeouts << options[:timeout] if options.key?(:timeout)
      method.call(*args, **options)
    end

    expect(client.clear_invoice(uuid: "u", invoice_hash: "h", invoice: "x", cleared: true)).to eq("clearanceStatus" => "CLEARED")
    expect(timeouts).to eq([{connect_timeout: 5}])
  end

  it "passes the raw response to before_parsing_response, so callers can read the status" do
    statuses = []
    client.before_parsing_response = ->(response) { statuses << response.status }
    stub_request(:post, url).to_return(status: 400, body: JSON.generate({validationResults: {}}), headers: {"Content-Type" => "application/json"})

    client.clear_invoice(uuid: "u", invoice_hash: "h", invoice: "x", cleared: true)

    expect(statuses).to eq([400])
  end

  it "returns an error hash when the request fails before a response" do
    stub_request(:post, url).to_timeout

    response = client.clear_invoice(uuid: "u", invoice_hash: "h", invoice: "x", cleared: true)

    expect(response).to include(:message)
  end

  it "sends the OTP without basic auth to issue a compliance CSID" do
    stub_request(:post, "#{ZATCA::Client::SANDBOX_BASE_URL}/compliance")
      .with(headers: {"OTP" => "123456"}, body: JSON.generate({csr: "abc"})) { |request| !request.headers.key?("Authorization") }
      .to_return(status: 200, body: JSON.generate({binarySecurityToken: "t"}), headers: {"Content-Type" => "application/json"})

    expect(client.issue_csid(csr: "abc", otp: "123456")).to eq("binarySecurityToken" => "t")
  end
end

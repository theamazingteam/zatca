module ZATCA
  class Tag
    TAG_IDS = {
      seller_name: 1,
      vat_registration_number: 2,
      timestamp: 3,
      invoice_total: 4,
      vat_total: 5,
      xml_invoice_hash: 6,
      ecdsa_signature: 7,
      ecdsa_public_key: 8,
      ecdsa_stamp_signature: 9 # TODO: is this needed ?
    }.freeze

    PHASE_1_TAGS = [
      :seller_name,
      :vat_registration_number,
      :timestamp,
      :invoice_total,
      :vat_total
    ].freeze

    attr_accessor :id, :key, :value

    def initialize(key:, value:)
      @id = TAG_IDS[key]
      @key = key
      @value = value.to_s
    end

    def to_h
      {id: @id, key: @key, value: @value}
    end

    def should_be_utf8_encoded?
      PHASE_1_TAGS.include?(key)
    end

    # Tag byte, length byte, value bytes. Built as binary so a UTF-8 value of
    # 128-255 bytes (a long Arabic seller name) does not hit an encoding error.
    def to_tlv
      bytes = @value.b
      raise ArgumentError, "#{key} is #{bytes.bytesize} bytes; a TLV value holds at most 255" if bytes.bytesize > 255

      [@id, bytes.bytesize].pack("CC") + bytes
    end
  end
end

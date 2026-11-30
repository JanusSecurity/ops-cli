# frozen_string_literal: true

require 'json'
require 'yaml'

module Ops
  # Seals plaintext values into kubeseal-encrypted blobs, for one or more
  # SealedSecret targets in a single namespace.
  #
  # One sealer instance binds to a namespace; #seal is called per
  # (secret_name, values) pair, so a caller that needs to seal several
  # secrets for the same tenant constructs one sealer and seals each in
  # turn:
  #
  #     sealer = Ops::SecretSealer.new(namespace: config.namespace)
  #     master  = sealer.seal(secret_name: 'foo-master-key', values: {...})
  #     stripe  = sealer.seal(secret_name: 'foo-stripe-config', values: {...})
  #     dbcreds = sealer.seal(secret_name: 'foo-db', type: :basic_auth,
  #                           values: { 'username' => '...', 'password' => '...' })
  #
  # The Secret manifest is built here and handed to kubeseal on stdin, so the
  # plaintext is never on a command line (where `ps` and failure messages
  # would show it). Supports the Secret types `kubectl create secret generic
  # --type=...` would; TLS / docker-registry would be separate sealer classes,
  # as they have different value shapes.
  class SecretSealer
    # Symbolic type name → Secret type.
    TYPES = {
      generic: 'Opaque',
      basic_auth: 'kubernetes.io/basic-auth'
    }.freeze

    # What the API server would accept: names and namespaces are DNS names,
    # data keys are restricted too. Checked here since kubectl no longer is.
    NAME = /\A[a-z0-9]([-a-z0-9.]{0,251}[a-z0-9])?\z/
    NAMESPACE = /\A[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?\z/
    DATA_KEY = /\A[-._a-zA-Z0-9]+\z/

    def initialize(namespace:)
      raise ArgumentError, "not a namespace: #{namespace.inspect}" unless NAMESPACE.match?(namespace.to_s)

      @namespace = namespace
    end

    # @param secret_name [String] name of the SealedSecret resource to produce
    # @param values [Hash{String=>String}] plaintext key=>value pairs to seal
    # @param type [Symbol] one of TYPES.keys; default :generic
    # @return [Hash{String=>String}] {key => base64 sealed blob}
    def seal(secret_name:, values:, type: :generic)
      raise ArgumentError, "unknown type: #{type.inspect} (known: #{TYPES.keys.inspect})" unless TYPES.key?(type)
      raise ArgumentError, 'values must not be empty' if values.empty?
      raise ArgumentError, "not a secret name: #{secret_name.inspect}" unless NAME.match?(secret_name.to_s)

      bad = values.keys.reject { |k| DATA_KEY.match?(k.to_s) }
      raise ArgumentError, "not secret data keys: #{bad.inspect}" if bad.any?

      sealed_yaml    = Ops::Shell.capture('kubeseal', '-o', 'yaml', stdin: manifest(secret_name, type, values))
      encrypted_data = YAML.safe_load(sealed_yaml).dig('spec', 'encryptedData')
      raise 'kubeseal output missing spec.encryptedData' unless encrypted_data

      encrypted_data
    end

    private

    attr_reader :namespace

    # The Secret, as kubectl's --dry-run would print it: data base64-encoded.
    def manifest(secret_name, type, values)
      JSON.generate(
        'apiVersion' => 'v1',
        'kind' => 'Secret',
        'metadata' => { 'name' => secret_name, 'namespace' => namespace },
        'type' => TYPES.fetch(type),
        'data' => values.to_h { |k, v| [k.to_s, [v.to_s].pack('m0')] }
      )
    end
  end
end

# frozen_string_literal: true

RSpec.describe Ops::SecretSealer do
  let(:sealer) { described_class.new(namespace: "demo") }

  let(:kubeseal_yaml) do
    <<~YAML
      kind: SealedSecret
      spec:
        encryptedData:
          api_key: SEALED_api_key_blob
          token: SEALED_token_blob
    YAML
  end

  # The manifest kubeseal was given on stdin, parsed.
  def manifest_given
    expect(Ops::Shell).to have_received(:capture).with("kubeseal", "-o", "yaml", stdin: kind_of(String))
    stdin = nil
    expect(Ops::Shell).to have_received(:capture) { |*_args, **kw| stdin = kw[:stdin] }
    JSON.parse(stdin)
  end

  describe "#seal" do
    context "input validation" do
      it "raises ArgumentError for an unknown type" do
        expect { sealer.seal(secret_name: "x", values: { "k" => "v" }, type: :weird) }
          .to raise_error(ArgumentError, /unknown type/)
      end

      it "raises ArgumentError when values is empty" do
        expect { sealer.seal(secret_name: "x", values: {}) }
          .to raise_error(ArgumentError, /values must not be empty/)
      end

      it "raises ArgumentError for a name, namespace or data key the API server would refuse" do
        expect { sealer.seal(secret_name: "My_Secret", values: { "k" => "v" }) }
          .to raise_error(ArgumentError, /not a secret name/)
        expect { sealer.seal(secret_name: "x", values: { "bad key" => "v" }) }
          .to raise_error(ArgumentError, /not secret data keys: \["bad key"\]/)
        expect { described_class.new(namespace: "Demo") }.to raise_error(ArgumentError, /not a namespace/)
      end
    end

    context "the manifest" do
      before { allow(Ops::Shell).to receive(:capture).and_return(kubeseal_yaml) }

      it "is a Secret for the name and namespace, with the values base64-encoded, on kubeseal's stdin" do
        sealer.seal(secret_name: "my-secret", values: { "api_key" => "abc", "token" => "xyz" })

        expect(manifest_given).to eq(
          "apiVersion" => "v1", "kind" => "Secret",
          "metadata" => { "name" => "my-secret", "namespace" => "demo" },
          "type" => "Opaque",
          "data" => { "api_key" => "YWJj", "token" => "eHl6" }
        )
      end

      it "sets the type for :basic_auth" do
        sealer.seal(secret_name: "creds", values: { "username" => "u", "password" => "p" }, type: :basic_auth)
        expect(manifest_given["type"]).to eq("kubernetes.io/basic-auth")
      end

      it "never puts a value on a command line" do
        sealer.seal(secret_name: "x", values: { "k" => "hunter2" })
        expect(Ops::Shell).to have_received(:capture) do |*args, **|
          expect(args.join(" ")).not_to include("hunter2")
        end
      end
    end

    context "kubeseal's answer" do
      it "returns the encryptedData hash from the kubeseal YAML" do
        allow(Ops::Shell).to receive(:capture).and_return(kubeseal_yaml)

        result = sealer.seal(secret_name: "x", values: { "k" => "v" })

        expect(result).to eq(
          "api_key" => "SEALED_api_key_blob",
          "token" => "SEALED_token_blob"
        )
      end

      it "raises when kubeseal output has no spec.encryptedData" do
        allow(Ops::Shell).to receive(:capture).and_return("kind: SealedSecret\nspec: {}\n")

        expect { sealer.seal(secret_name: "x", values: { "k" => "v" }) }
          .to raise_error(/kubeseal output missing spec.encryptedData/)
      end
    end
  end
end

# frozen_string_literal: true

require "tmpdir"

RSpec.describe Ops::PodExec do
  let(:task) { Object.new.extend(described_class) }

  # Puts a kubectl on the PATH that runs the given shell script.
  def with_kubectl(script)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "kubectl"), "#!/bin/sh\n#{script}\n", perm: 0o755)
      path = ENV.fetch("PATH")
      ENV["PATH"] = "#{dir}:#{path}"
      yield
    ensure
      ENV["PATH"] = path
    end
  end

  describe "#find_pod" do
    def find_pod = task.__send__(:find_pod, namespace: "apps", release_name: "demo")

    it "returns the newest pod: the last, as kubectl sorts them by age" do
      with_kubectl('printf "demo-old demo-new"') { expect(find_pod).to eq("demo-new") }
    end

    it "returns an empty string when there are no pods" do
      with_kubectl("exit 0") { expect(find_pod).to eq("") }
    end

    it "raises with kubectl's own error when kubectl fails" do
      with_kubectl('echo "You must be logged in to the server" >&2; exit 1') do
        expect { find_pod }.to raise_error(Ops::Shell::Error, /You must be logged in to the server/)
      end
    end

    it "asks for the release's running pods in the namespace, oldest first" do
      allow(Ops::Shell).to receive(:capture).and_return("")
      find_pod
      expect(Ops::Shell).to have_received(:capture).with(
        "kubectl", "get", "pods", "-n", "apps", "-l", "app.kubernetes.io/instance=demo",
        "--field-selector", "status.phase=Running", "--sort-by=.metadata.creationTimestamp",
        "-o", "jsonpath={.items[*].metadata.name}"
      )
    end
  end

  describe "#open_in_pod" do
    def open_in_pod
      task.__send__(:open_in_pod, namespace: "apps", release_name: "demo", target: "Demo",
        command: "bin/rails console", label: "Rails console")
    end

    before { allow(task).to receive(:exec) }

    it "runs the command in the pod it found" do
      with_kubectl("printf demo-1") do
        expect { open_in_pod }.to output("Connecting to Demo Rails console (pod: demo-1)...\n").to_stdout
      end
      expect(task).to have_received(:exec)
        .with("kubectl", "exec", "-i", "-t", "-n", "apps", "demo-1", "--", "sh", "-c", "bin/rails console")
    end

    it "says there are no pods when there are none, and runs nothing" do
      with_kubectl("exit 0") { expect { open_in_pod }.to raise_error(/No running pods found for Demo/) }
      expect(task).not_to have_received(:exec)
    end

    it "doesn't say there are no pods when kubectl failed, and runs nothing" do
      with_kubectl('echo "connection refused" >&2; exit 1') do
        expect { open_in_pod }.to raise_error(Ops::Shell::Error, /connection refused/)
      end
      expect(task).not_to have_received(:exec)
    end
  end
end

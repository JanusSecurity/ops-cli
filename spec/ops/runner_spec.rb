# frozen_string_literal: true

RSpec.describe Ops::Runner do
  let(:deploy_task) do
    <<~RUBY
      module Ops
        module Tasks
          class Deploy < Ops::Task
            desc "deploy NAME", "deploy a tenant"

            def task_options
              opts.option :dry_run, type: :boolean, default: false
            end

            def call
              puts "deploying \#{opts.positional.first} dry_run=\#{opts.dry_run}"
            end
          end
        end
      end
    RUBY
  end

  let(:nested_task) do
    <<~RUBY
      module Ops
        module Tasks
          module Console
            class Rails < Ops::Task
              desc "console:rails NAME", "rails console"

              def call
                puts "rails for \#{opts.positional.first}"
              end
            end
          end
        end
      end
    RUBY
  end

  def run(argv, dir)
    described_class.new(argv, ops_root: dir).run
  end

  describe "#run" do
    it "routes to the matching task with the remaining argv" do
      with_ops_root("deploy.rb" => deploy_task) do |dir|
        expect { run(["deploy", "demo", "--dry-run"], dir) }
          .to output(/deploying demo dry_run=true/).to_stdout
      end
    end

    it "returns 1 and prints an error for an unknown command" do
      with_ops_root("deploy.rb" => deploy_task) do |dir|
        expect {
          @rc = run(["nope"], dir)
        }.to output(/Unknown command: nope/).to_stderr
        expect(@rc).to eq(1)
      end
    end

    it "prints the task list for --help / no args" do
      with_ops_root("deploy.rb" => deploy_task) do |dir|
        expect { run([], dir) }
          .to output(%r{bin/ops deploy +# deploy a tenant}).to_stdout
      end
    end

    it "lists tasks for -T (alias for --help)" do
      with_ops_root("deploy.rb" => deploy_task, "console/rails.rb" => nested_task) do |dir|
        expect { run(["-T"], dir) }
          .to output(/console:rails/).to_stdout
      end
    end

    it "shows per-task help via `<cmd> --help`" do
      with_ops_root("deploy.rb" => deploy_task) do |dir|
        expect { run(["deploy", "--help"], dir) }
          .to output(/deploy a tenant/).to_stdout
      end
    end

    context "with a task that declares its arguments" do
      let(:sealing_task) do
        <<~RUBY
          module Ops
            module Tasks
              module Secrets
                class AppKeys < Ops::Task
                  desc "Seal a tenant's app keys"

                  def task_options
                    opts.argument :tenant, desc: "Tenant name"
                  end

                  def call
                    puts "sealing \#{opts.tenant}"
                  end
                end
              end
            end
          end
        RUBY
      end

      it "shows the usage line with a usage error, and doesn't run the task" do
        with_ops_root("secrets/app_keys.rb" => sealing_task) do |dir|
          expect {
            expect(run(["secrets:app-keys"], dir)).to eq(1)
          }.to output("ERROR: TENANT is required\nUsage: bin/ops secrets:app-keys TENANT\n").to_stderr
            .and output("").to_stdout
        end
      end

      [
        ["help", "secrets:app-keys"], ["secrets:app-keys", "help"], ["secrets:app-keys", "demo", "--help"]
      ].each do |argv|
        it "shows its help for `#{argv.join(' ')}`" do
          with_ops_root("secrets/app_keys.rb" => sealing_task) do |dir|
            expect { run(argv, dir) }
              .to output(%r{Usage: bin/ops secrets:app-keys TENANT\n.*TENANT  Tenant name}m).to_stdout
          end
        end
      end

      it "points to per-task help from the task list" do
        with_ops_root("secrets/app_keys.rb" => sealing_task) do |dir|
          expect { run([], dir) }.to output(%r{Run `bin/ops help COMMAND`}).to_stdout
        end
      end
    end

    it "returns 1 and prints the error when a task raises" do
      raising = <<~RUBY
        module Ops
          module Tasks
            class Boom < Ops::Task
              desc "boom", "raises"
              def call
                raise StandardError, "kaboom"
              end
            end
          end
        end
      RUBY
      with_ops_root("boom.rb" => raising) do |dir|
        expect {
          @rc = run(["boom"], dir)
        }.to output(/ERROR: kaboom/).to_stderr
        expect(@rc).to eq(1)
      end
    end

    it "returns 0 when a task short-circuits via already_done?" do
      skipping = <<~RUBY
        module Ops
          module Tasks
            class Noop < Ops::Task
              desc "noop", "no-op"
              def already_done?; true; end
              def call; raise "should not run"; end
            end
          end
        end
      RUBY
      with_ops_root("noop.rb" => skipping) do |dir|
        expect(run(["noop"], dir)).to eq(0)
      end
    end
  end

  describe "lib loading" do
    let(:lib_file) do
      <<~RUBY
        class TenantTask < Ops::Task
        end
      RUBY
    end

    let(:task_using_lib) do
      <<~RUBY
        module Ops
          module Tasks
            class Deploy < TenantTask
              desc "deploy", "deploy"
              def call; end
            end
          end
        end
      RUBY
    end

    it "eagerly loads ops/lib/**/*.rb at construction" do
      with_ops_root({}, "tenant_task.rb" => lib_file) do |dir|
        described_class.new([], ops_root: dir)
        expect(defined?(TenantTask)).to eq("constant")
      end
    ensure
      Object.__send__(:remove_const, :TenantTask) if defined?(TenantTask)
    end

    it "loads lib before tasks so tasks can reference lib constants" do
      with_ops_root({ "deploy.rb" => task_using_lib }, "tenant_task.rb" => lib_file) do |dir|
        runner = described_class.new(["deploy"], ops_root: dir)
        expect { runner.run }.not_to raise_error
      end
    ensure
      Object.__send__(:remove_const, :TenantTask) if defined?(TenantTask)
    end

    it "is a no-op when ops/lib does not exist" do
      with_ops_root("deploy.rb" => task_using_lib.sub("TenantTask", "Ops::Task")) do |dir|
        expect { described_class.new([], ops_root: dir) }.not_to raise_error
      end
    end
  end

  describe ".default_ops_root" do
    it "honors OPS_ROOT when set" do
      ENV["OPS_ROOT"] = "/tmp/somewhere"
      expect(described_class.default_ops_root.to_s).to eq("/tmp/somewhere")
    ensure
      ENV.delete("OPS_ROOT")
    end
  end
end

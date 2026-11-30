# frozen_string_literal: true

RSpec.describe "entry points" do
  it "loads the framework from ops/cli" do
    expect(defined?(Ops::Runner) && defined?(Ops::Task) && defined?(Ops::Shell)).to be_truthy
  end

  it "still loads it from janus_ops, the gem's first name" do
    expect { require "janus_ops" }.not_to raise_error
    expect($LOADED_FEATURES.grep(%r{/ops/cli\.rb\z})).not_to be_empty
  end
end

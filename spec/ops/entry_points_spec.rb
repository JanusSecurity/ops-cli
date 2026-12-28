# frozen_string_literal: true

RSpec.describe "entry points" do
  it "loads the framework from ops/cli" do
    expect(defined?(Ops::Runner) && defined?(Ops::Task) && defined?(Ops::Shell)).to be_truthy
  end
end

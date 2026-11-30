# frozen_string_literal: true

require "fileutils"
require "tmpdir"

# Helper: build a temporary ops/ tree (with tasks/ and optional lib/ subdirs),
# yield the ops dir path, then clean up the tmpdir and any constants the test
# defined under Ops::Tasks (loaded files mutate the global Ops::Tasks namespace,
# so cross-test leakage is real regardless of Runner being per-instance).
module WithOpsRoot
  def with_ops_root(task_files, lib_files = {})
    Dir.mktmpdir("ops-") do |dir|
      ops_root = File.join(dir, "ops")
      write_tree(File.join(ops_root, "tasks"), task_files)
      write_tree(File.join(ops_root, "lib"), lib_files)

      begin
        yield ops_root
      ensure
        purge_tasks_namespace!
      end
    end
  end

  def write_tree(root, files)
    files.each do |relpath, contents|
      full = File.join(root, relpath)
      FileUtils.mkdir_p(File.dirname(full))
      File.write(full, contents)
    end
  end

  def purge_tasks_namespace!
    purge_module(Ops::Tasks)
  end

  def purge_module(mod)
    mod.constants.each do |sym|
      const = mod.const_get(sym)
      purge_module(const) if const.is_a?(Module) && !const.is_a?(Class)
      mod.__send__(:remove_const, sym)
    end
  end
end

RSpec.configure do |config|
  config.include WithOpsRoot
end

{
  # Diff editor / viewer for jujutsu. Pair with the following in jj's config.toml:
  #
  #   [ui]
  #   diff-editor = ["nvim", "-c", "DiffEditor $left $right $output"]
  #   diff-instructions = false
  #
  #   [merge-tools.hunk]
  #   program = "sh"
  #   diff-invocation-mode = "dir"
  #   diff-do-chdir = false
  #   conflict-marker-style = "snapshot"
  #   diff-args = ["-c", 'exec nvim -c "HunkDiffView $1 $2" </dev/tty >/dev/tty', "hunk-difftool", "$left", "$right"]
  plugins.hunk = {
    enable = true;
    settings = {
      ui.tree.mode = "compact";
    };
  };
}

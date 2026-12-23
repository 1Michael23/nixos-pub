{
  pkgs,
  lib,
  inputs,
  ...
}:

let
  # Chain to the repo's own hook first, then enforce the attribution ban.
  # `programs.git.hooks` sets a global core.hooksPath, so without this
  # dispatcher every repo would lose its existing hooks.
  hookScript = pkgs.writeShellScript "git-hook" ''
    set -eu
    hook="$(basename "$0")"
    common_dir="$(git rev-parse --git-common-dir)"
    repo_hook="$common_dir/hooks/$hook"
    if [ -x "$repo_hook" ]; then
      "$repo_hook" "$@" || exit $?
    fi
    if [ "$hook" = "commit-msg" ]; then
      msg_file="$1"
      if grep -Eiq '^[[:space:]]*(Co-Authored-By:.*(Claude|noreply@anthropic\.com)|Claude-Session:|[^[:alnum:]]*Generated with.*Claude Code|noreply@anthropic\.com)' "$msg_file"; then
        echo "commit-msg: refusing AI attribution in commit message" >&2
        echo "Remove Claude/Anthropic attribution and try again." >&2
        exit 1
      fi
    fi
  '';

  # No push-to-checkout: its mere presence replaces git's own
  # receive.denyCurrentBranch=updateInstead working-tree update.
  gitHooks = [
    "applypatch-msg"
    "pre-applypatch"
    "post-applypatch"
    "pre-commit"
    "pre-merge-commit"
    "prepare-commit-msg"
    "commit-msg"
    "post-commit"
    "pre-rebase"
    "post-checkout"
    "post-merge"
    "pre-push"
    "pre-receive"
    "update"
    "proc-receive"
    "post-receive"
    "post-update"
    "reference-transaction"
    "pre-auto-gc"
    "post-rewrite"
    "sendemail-validate"
    "p4-changelist"
    "p4-prepare-changelist"
    "p4-post-changelist"
    "p4-pre-submit"
    "post-index-change"
  ];
in
{
  programs.claude-code = {
    enable = true;
    package = inputs.claude-code.packages.${pkgs.stdenv.hostPlatform.system}.claude-code;
    mutableSettings = false;

    settings = {
      model = "opus";
      theme = "dark";
      skipWorkflowUsageWarning = true;

      attribution = false;

      # Deny credential paths to the Read tool (and Edit/Write, which inherit
      # Read deny rules). Absolute paths need `//` here: a single `/` anchors
      # at the settings source, so `Read(/run/...)` would match
      # `~/.claude/run/...` and protect nothing. `~/.config/sops-nix` is a
      # symlink into the runtime secrets dir, so the real path is listed too;
      # it holds the private age key. Bash is unsandboxed behind the normal
      # permission prompts, matching OpenCode's edit/shell/web ask policy.
      permissions.deny = [
        "Read(~/.ssh/**)"
        "Read(~/.config/sops/**)"
        "Read(~/.config/sops-nix/**)"
        "Read(~/.docker/**)"
        "Read(~/.config/gh/**)"
        "Read(~/.git-credentials)"
        "Read(~/.config/git/credentials)"
        "Read(//run/user/*/secrets.d/**)"
      ];
    };

    context = ''
      Never add Co-Authored-By, "Generated with Claude Code", Claude-Session,
      or any other AI attribution to commit messages or pull request
      descriptions. Follow the repository's AGENTS.md.
    '';
  };

  # Global dispatcher: blocks manual attribution even if the model ignores the
  # attribution settings, while preserving each repo's existing hooks.
  # `git commit --no-verify` still bypasses it.
  programs.git.hooks = lib.genAttrs gitHooks (_: hookScript);
}

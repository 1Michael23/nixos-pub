{
  pkgs,
  lib,
  isLinux ? false,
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
      if grep -Eiq '^[[:space:]]*(Co-Authored-By:.*(Claude|noreply@anthropic\.com)|Claude-Session:|Generated with.*Claude Code|noreply@anthropic\.com)' "$msg_file"; then
        echo "commit-msg: refusing AI attribution in commit message" >&2
        echo "Remove Claude/Anthropic attribution and try again." >&2
        exit 1
      fi
    fi
  '';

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
    "push-to-checkout"
    "pre-auto-gc"
    "post-rewrite"
    "sendemail-validate"
    "fsmonitor-watchman"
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
    mutableSettings = false;

    settings = {
      model = "opus";
      theme = "dark";
      skipWorkflowUsageWarning = true;

      attribution = false;
      includeCoAuthoredBy = false;

      # The sandbox only covers Bash, so the Read tool (and the Edit/Write
      # tools, which inherit Read deny rules) needs its own rules. Absolute
      # paths need `//` here: a single `/` anchors at the settings source, so
      # `Read(/run/...)` would match `~/.claude/run/...` and protect nothing.
      # `~/.config/sops-nix/secrets` is a symlink into the runtime secrets dir,
      # so the real path is listed too; it holds the private age key.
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

      sandbox = {
        enabled = true;
        autoAllowBashIfSandboxed = true;
        allowUnsandboxedCommands = false;
        failIfUnavailable = true;

        # nix needs the daemon socket (seccomp blocks it) and libgit2 chokes
        # on the sandbox's .gitmodules mask; git commit needs gpg-agent to sign.
        # Only the subcommands the agent loop actually needs go unsandboxed:
        # `nix run` stays sandboxed except for the repo's own lint apps, and
        # `nix shell`/`develop` are never allowed out.
        excludedCommands = [
          "nix build *"
          "nix eval *"
          "nix flake *"
          "nix fmt *"
          "nix log *"
          "nix run .#check *"
          "nix run .#check-eval *"
          "nix-eval-jobs *"
          "nh *"
          "git commit *"
        ];

        filesystem = {
          allowWrite = [
            "~/.cache/nix"
            "~/.local/state/nix"
          ];
          # Sandbox paths are real paths (`/run/...` is absolute, unlike the
          # permission rules above), and on Linux a wildcard only works after
          # the first directory name of the full path. `~/.config/sops-nix`
          # points into the runtime dir, so both sides are denied here.
          denyRead = [
            "~/.ssh"
            "~/.config/sops"
            "~/.config/sops-nix"
            "/run/user/*/secrets.d"
            "~/.docker"
            "~/.config/gh"
            "~/.git-credentials"
            "~/.config/git/credentials"
          ];
        };

        network.allowedDomains = [
          "api.anthropic.com"
          "claude.ai"
          "platform.claude.com"
          "cache.nixos.org"
          "github.com"
          "api.github.com"
          "codeload.github.com"
          "raw.githubusercontent.com"
          "objects.githubusercontent.com"
        ];
      };
    };

    context = ''
      Never add Co-Authored-By, "Generated with Claude Code", Claude-Session,
      or any other AI attribution to commit messages or pull request
      descriptions. Follow the repository's AGENTS.md.
    '';
  };

  home.packages = lib.optionals isLinux [
    pkgs.bubblewrap
    pkgs.socat
  ];

  # Global dispatcher: blocks manual attribution even if the model ignores the
  # attribution settings, while preserving each repo's existing hooks.
  # `git commit --no-verify` still bypasses it.
  programs.git.hooks = lib.genAttrs gitHooks (_: hookScript);
}

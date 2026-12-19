_: {
  sops = {
    defaultSopsFile = ../../secrets/proxmox.yaml;
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];

    secrets = {
      "airvpn-wg" = { };
      "opencode-go-api-key" = { };
      "deepseek-api-key" = { };
      "hermes-dashboard-session-token" = { };
    };
  };
}

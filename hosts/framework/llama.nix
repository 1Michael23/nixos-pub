{ pkgs, ... }:

{
  # 24 GiB GTT cap. The BIOS UMA/VRAM carveout is set to 512 MiB, so the
  # OS sees ~30.6 GiB of RAM; 24 GiB leaves enough headroom for a loaded model.
  # `ttm.page_pool_size` is intentionally left at its default: it is a page
  # cache pool limit, not the GTT mapping size.
  boot.kernelParams = [ "ttm.pages_limit=6291456" ];

  # Pi is installed through modules/home/editors/pi.nix.
  environment.systemPackages = [ pkgs.llama-cpp-vulkan ];

  systemd.user.services.llama-router = {
    description = "llama.cpp router (Vulkan)";
    wantedBy = [ "default.target" ];
    path = [ pkgs.coreutils ];

    script = ''
      mkdir -p "$HOME/models"
      # Idle sleep destroys the model/context, freeing memory. There is no
      # disk swap, so leaving a model idle-loaded is what keeps a closed lid
      # from pushing the 30 GiB of RAM into OOM.
      # Qwen4-35B-A3B has a ~20B n-gram embedding table (engram) alongside
      # the ~20.5 GiB UD-IQ4_XS weights. Keep it mmap'd from the SSD and on
      # the CPU: eager loading exhausts this 30 GiB machine's RAM. Lazy mode
      # loads its pages on demand instead of faulting the whole table in.
      # 128K context with q8_0 K/V stays within the 24 GiB GTT cap. One
      # slot avoids multiplying KV and checkpoint memory; Pi is a single
      # user client. MTP depth 2 is the sweet spot for Qwen4. Keep the
      # vision projector on the CPU and cache-ram small to leave ~2 GiB
      # of GTT and ~4 GiB of RAM headroom on this 30 GiB machine.
      exec ${pkgs.llama-cpp-vulkan}/bin/llama-server \
        --models-dir "$HOME/models" \
        --models-max 1 \
        --sleep-idle-seconds 900 \
        --jinja \
        -ngl 999 \
        -c 131072 \
        --parallel 1 \
        -fa on \
        --cache-type-k q8_0 --cache-type-v q8_0 \
        --load-mode mmap \
        --lazy-mode on \
        -ot per_layer_token_embd=CPU \
        --spec-type draft-mtp --spec-draft-n-max 2 \
        --no-mmproj-offload \
        --image-min-tokens 1024 \
        --ctx-checkpoints 8 --checkpoint-min-step 0 \
        --cache-ram 512 \
        --reasoning auto \
        --host 127.0.0.1 --port 8080
    '';

    serviceConfig = {
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
}

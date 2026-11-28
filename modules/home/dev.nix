{ pkgs, ... }: {
  home.packages = with pkgs; [
    (fenix.latest.withComponents [
      "cargo"
      "clippy"
      "rust-analyzer"
      "rust-src"
      "rustc"
      "rustfmt"
    ])
    uv
    python3
    bun
    # The newest major in nixpkgs, for scripts that need Node itself. Slim: no
    # npm, npx or corepack; bun and bunx do that work.
    nodejs-slim_latest
  ];

  home.sessionVariables = {
    RUST_BACKTRACE = "1";
    # Panics keep their backtraces; error values (anyhow, eyre) stop paying
    # for a capture each. A project that wants them sets 1 in its devShell.
    RUST_LIB_BACKTRACE = "0";
  };
}

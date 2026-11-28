{
  config,
  lib,
  pkgs,
  ...
}:
let
  user = config.system.primaryUser;
  inherit (config.users.users.${user}) home;
  profile = "/etc/profiles/per-user/${user}/bin";
  # ChatGPT.app writes its tools into the shared ~/.codex/config.toml. These
  # call back into that app, so T3's Codex cannot start them.
  desktopPlugins = [
    "codex-app-tools@openai-bundled"
    "visualize@openai-bundled"
    "browser@openai-bundled"
    "unified-computer-use@openai-bundled"
    "documents@openai-primary-runtime"
    "pdf@openai-primary-runtime"
    "spreadsheets@openai-primary-runtime"
    "presentations@openai-primary-runtime"
    "template-creator@openai-primary-runtime"
  ];
  overrides = [
    # Written relative to the desktop app's working directory; given the full
    # path, the computer-use server runs from any thread.
    ''mcp_servers.computer-use.command="${home}/.codex/computer-use/Codex Computer Use.app/Contents/SharedSupport/SkyComputerUseClient.app/Contents/MacOS/SkyComputerUseClient"''
    "mcp_servers.node_repl.enabled=false"
  ]
  ++ map (plugin: ''plugins."${plugin}".enabled=false'') desktopPlugins;
  policy = (pkgs.formats.json { }).generate "t3code-policy.json" {
    schemaVersion = 1;
    organization = "dots";
    settings.idleCompaction = {
      value = "beforeCacheExpires";
      locked = false;
    };
    limits = {
      # Product analytics and relay tracing off; a limit can only disable.
      telemetry = false;
      # Remote features nothing here uses: other devices, webhook-started
      # tasks, tunnels to local servers and importing browser cookies.
      connect = false;
      webhookTasks = false;
      previewTunnel = false;
      browserCookieImport = false;
      providers.instances = {
        codex = {
          locked = false;
          # The computer-use helper answers only OpenAI's signed Codex, so
          # T3 runs the one ChatGPT.app ships and updates; the Nix codex
          # stays for the terminal and Neovim.
          binaryPath = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex";
          launchArgs = lib.escapeShellArgs (
            lib.concatMap (value: [
              "-c"
              value
            ]) overrides
          );
        };
        claudeAgent = {
          locked = false;
          binaryPath = "${profile}/claude";
        };
      };
    };
  };
in
{
  system.build.t3code-policy = policy;
  # T3's documented machine policy leaves login, history and UI state mutable.
  system.activationScripts.postActivation.text = lib.mkAfter ''
    install -d -o root -g wheel -m755 '/Library/Application Support/T3Code'
    install -o root -g wheel -m644 ${policy} '/Library/Application Support/T3Code/policy.json'
  '';
}

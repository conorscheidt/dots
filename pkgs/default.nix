final: prev: {
  # nixpkgs' mixxx builds from source for Linux only.
  mixxx-bin = final.callPackage ./mixxx-bin { };
  openfader = final.callPackage ./openfader { };
  # Mixxx drives the Mixtrack, so Serato DJ Lite is built on demand, not
  # installed. The house DDJ-FLX10 needs Serato DJ Pro (hardware-unlocked), same library.
  serato-dj-lite = final.callPackage ./serato-dj-lite { };
  instant-space-switcher =
    final.lib.warnIf (final.lib.versionAtLeast prev.instant-space-switcher.version "3.1")
      "instant-space-switcher: nixpkgs has ${prev.instant-space-switcher.version}; drop the override in pkgs/default.nix"
      (
        prev.instant-space-switcher.overrideAttrs (
          finalAttrs: _: {
            version = "3.1";
            src = final.fetchurl {
              url = "https://github.com/jurplel/InstantSpaceSwitcher/releases/download/v${finalAttrs.version}/InstantSpaceSwitcher-${finalAttrs.version}.dmg";
              hash = "sha256-rsy241SZcA1Ot/cdfRKwrFnRtCfLMV8nW6HfA9nJ5eo=";
            };
          }
        )
      );
  # nixpkgs trusts only the keychain, which lacks the system roots, and falls
  # back on NIX_SSL_CERT_FILE; an app launched by launchd (T3 Code) has no such
  # variable and fails every TLS handshake.
  claude-code = prev.claude-code.overrideAttrs (old: {
    postFixup = (old.postFixup or "") + ''
      substituteInPlace $out/bin/claude \
        --replace-fail "CLAUDE_CODE_CERT_STORE-'system'" "CLAUDE_CODE_CERT_STORE-'bundled,system'"
    '';
  });
  # nixpkgs is at 1.7.9 (no macOS 26/27 fixes), and its fixupPhase strips and
  # ad-hoc re-signs the bundle, dropping Skim's Developer ID signature (which
  # keeps its Documents-folder grant stable). Keep the bundle as shipped.
  skimpdf =
    final.lib.warnIf (final.lib.versionAtLeast prev.skimpdf.version "1.7.20")
      "skimpdf: nixpkgs has ${prev.skimpdf.version}; drop the version bump in pkgs/default.nix (keep dontFixup)"
      (
        prev.skimpdf.overrideAttrs (
          finalAttrs: _: {
            version = "1.7.20";
            src = final.fetchurl {
              name = "Skim-${finalAttrs.version}.dmg";
              url = "mirror://sourceforge/project/skim-app/Skim/Skim-${finalAttrs.version}/Skim-${finalAttrs.version}.dmg";
              hash = "sha256-UvON2Q+XXfogx39+CfbeuahdsC2Ccc18eSzNN2rT2ks=";
            };
            dontFixup = true;
          }
        )
      );
}

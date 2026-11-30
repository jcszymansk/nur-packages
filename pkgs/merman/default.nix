{ lib
, stdenv
, bash
, rustPlatform
, fetchFromGitHub
, makeDesktopItem
, copyDesktopItems
, makeWrapper
, xdg-utils
, coreutils
, makeFontsConf
, dejavu_fonts
, symlinkJoin
, fontconfig
, ...
}:

let
  # The upstream `cli-release` artifact profile
  # (capabilities/artifact-profiles-v2.json) plus
  # `experimental-system-font-query`: merman's own Linux font discovery only
  # scans /usr/share/fonts and ~/.fonts and skips symlinks, so on NixOS it
  # finds nothing and every PNG/JPEG/PDF render fails. The platform provider
  # asks fontconfig instead.
  releaseFeatures = [
    "all-diagrams"
    "analysis"
    "ascii"
    "experimental-system-font-query"
    "fixes"
    "icons"
    "jpeg"
    "layout-cytoscape"
    "layout-elk"
    "markdown"
    "math"
    "native-fonts"
    "network-icons"
    "parallel-markdown"
    "pdf"
    "png"
    "rustdoc"
    "shell-completions"
    "svg"
    "system-clock"
    "system-fonts"
    "system-random"
    "system-timezone"
    "system-timing"
    "windows-platform-font-default"
  ];

  mimeTypes = [
    "text/vnd.mermaid"
    "application/vnd.mermaid"
  ];
in
rustPlatform.buildRustPackage rec {
  pname = "merman";
  version = "0.11.0";

  src = fetchFromGitHub {
    owner = "Latias94";
    repo = "merman";
    rev = "v${version}";
    hash = "sha256-sF0JRMT+7nBs/Irr3MUlfRCDsExhibK5LcGU78U3JK0=";
  };

  # Backport from upstream main: platform-provided font paths are read through
  # their canonical path. v0.11.0 rejects any font with a symlinked ancestor,
  # which is every font fontconfig reports on NixOS.
  patches = [ ./read-canonical-font-path.patch ];

  cargoLock.lockFile = "${src}/Cargo.lock";

  buildType = "dist";
  buildNoDefaultFeatures = true;
  buildFeatures = releaseFeatures;
  cargoBuildFlags = [
    "--package=merman-cli"
    "--bin=merman-cli"
  ];

  env.AWS_LC_SYS_USE_SYSTEM = "0";

  nativeBuildInputs = [
    makeWrapper
  ] ++ lib.optionals stdenv.hostPlatform.isLinux [
    copyDesktopItems
  ];

  # Host bash, so patchShebangs can rewrite merman-view under strictDeps.
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ bash ];

  # The upstream suite pins rendered bytes against fixtures and needs the
  # network for icon tests; the install check below covers the shipped binary.
  doCheck = false;

  desktopItems = [
    (makeDesktopItem {
      name = "merman";
      desktopName = "Merman";
      genericName = "Mermaid Diagram Viewer";
      comment = "Render Mermaid diagrams and open them in an image viewer";
      exec = "merman-view %F";
      icon = "image-x-generic";
      terminal = false;
      categories = [ "Graphics" "Viewer" ];
      mimeTypes = mimeTypes;
      startupNotify = false;
    })
  ];

  postInstall = ''
    completions=crates/merman-cli/assets/completions
    install -Dm0644 "$completions/merman-cli.bash" \
      "$out/share/bash-completion/completions/merman-cli"
    install -Dm0644 "$completions/_merman-cli" \
      "$out/share/zsh/site-functions/_merman-cli"
    install -Dm0644 "$completions/merman-cli.fish" \
      "$out/share/fish/vendor_completions.d/merman-cli.fish"

    install -Dm0644 -t "$out/share/man/man1" crates/merman-cli/assets/man/*.1
    install -Dm0644 -t "$out/share/doc/merman" \
      LICENSE-APACHE LICENSE-MIT THIRD_PARTY_NOTICES.md
  '' + lib.optionalString stdenv.hostPlatform.isLinux ''
    install -Dm0644 ${./mermaid-mime.xml} "$out/share/mime/packages/merman.xml"
    install -Dm0755 ${./merman-view.sh} "$out/bin/merman-view"
    patchShebangs "$out/bin/merman-view"
    wrapProgram "$out/bin/merman-view" \
      --prefix PATH : ${lib.makeBinPath [ coreutils xdg-utils ]}:$out/bin
  '';

  # fontique dlopens libfontconfig for the platform font provider.
  postFixup = lib.optionalString stdenv.hostPlatform.isLinux ''
    patchelf --add-rpath ${lib.makeLibraryPath [ fontconfig ]} "$out/bin/merman-cli"
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck

    # Rendering refuses to run without a font source and the sandbox has none.
    # The fonts are symlinks, as in any NixOS profile.
    export FONTCONFIG_FILE=${makeFontsConf {
      fontDirectories = [ (symlinkJoin { name = "merman-check-fonts"; paths = [ dejavu_fonts ]; }) ];
    }}
    export HOME="$TMPDIR"

    "$out/bin/merman-cli" --version | grep -F ${lib.escapeShellArg version}

    printf 'flowchart LR\n  Source --> Merman --> SVG\n' > smoke.mmd
    "$out/bin/merman-cli" render smoke.mmd --output smoke.svg
    grep -q '<svg' smoke.svg
    # Same invocation as merman-view, including rendering over a mktemp file.
    png="$(mktemp -p "$PWD" smoke.XXXXXX.png)"
    "$out/bin/merman-cli" render smoke.mmd --format png --background white --output "$png"
    head -c 8 "$png" | od -An -tx1 | grep -q '89 50 4e 47 0d 0a 1a 0a'
  '' + lib.optionalString stdenv.hostPlatform.isLinux ''
    patchelf --print-rpath "$out/bin/merman-cli" | grep -qF ${lib.getLib fontconfig}/lib

    for mime in ${lib.escapeShellArgs mimeTypes}; do
      grep -q "type=\"$mime\"" "$out/share/mime/packages/merman.xml"
      grep -Eq "^MimeType=(.*;)?$mime(;|\$)" "$out/share/applications/merman.desktop"
    done
    head -n1 "$out/bin/.merman-view-wrapped" | grep -qF "${bash}/bin/bash"
    "$out/bin/merman-view" 2>/dev/null && exit 1 || test $? -eq 64
  '' + ''
    runHook postInstallCheck
  '';

  meta = with lib; {
    description = "Headless Mermaid-compatible diagram renderer (SVG, PNG, JPEG, PDF, terminal)";
    homepage = "https://github.com/Latias94/merman";
    changelog = "https://github.com/Latias94/merman/blob/v${version}/CHANGELOG.md";
    # ELK layout (layout-elk) is a port of EPL-2.0 code.
    license = with licenses; [ mit asl20 epl20 ];
    maintainers = [ "jacekszymanski" ];
    platforms = platforms.linux ++ platforms.darwin;
    mainProgram = "merman-cli";
  };
}

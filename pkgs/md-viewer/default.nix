{ lib
, stdenv
, rustPlatform
, fetchFromGitHub
, desktop-file-utils
, libGL
, libxkbcommon
, wayland
, libx11
, libxcursor
, libxi
, libxrandr
, libxrender
, libxcb
, fontconfig
, dbus
, ...
}:

let
  # winit, glutin, fontique (fontconfig-dlopen) and rfd's portal dialog all
  # dlopen their system libraries instead of linking them, so they never end
  # up in NEEDED and must be put on the RUNPATH by hand.
  dlopenLibraries = [
    libGL
    libxkbcommon
    wayland
    libx11
    libxcursor
    libxi
    libxrandr
    libxrender
    libxcb
    fontconfig
    dbus
  ];

  appId = "io.github.aydiler.md-viewer";
in
rustPlatform.buildRustPackage rec {
  pname = "md-viewer";
  version = "0.3.20";

  src = fetchFromGitHub {
    owner = "aydiler";
    repo = "md-viewer";
    rev = "v${version}";
    hash = "sha256-U5Zo6/1U/doN2Iw4Am6PiOubLwV2Lld5F+1jgJ9oXvw=";
  };

  cargoLock.lockFile = "${src}/Cargo.lock";

  # Many tests open windows or read the user's font catalogue.
  doCheck = false;

  postInstall = lib.optionalString stdenv.hostPlatform.isLinux ''
    install -Dm0644 data/md-viewer.desktop "$out/share/applications/${appId}.desktop"
    substituteInPlace "$out/share/applications/${appId}.desktop" \
      --replace-fail "Icon=text-markdown" "Icon=${appId}"
    install -Dm0644 data/${appId}.png "$out/share/icons/hicolor/256x256/apps/${appId}.png"
    install -Dm0644 data/${appId}.metainfo.xml "$out/share/metainfo/${appId}.metainfo.xml"
  '' + ''
    install -Dm0644 -t "$out/share/doc/md-viewer" LICENSE THIRD_PARTY_NOTICES
  '';

  postFixup = lib.optionalString stdenv.hostPlatform.isLinux ''
    patchelf --add-rpath ${lib.makeLibraryPath dlopenLibraries} "$out/bin/md-viewer"
  '';

  doInstallCheck = stdenv.hostPlatform.isLinux;
  nativeInstallCheckInputs = [ desktop-file-utils ];
  installCheckPhase = ''
    runHook preInstallCheck

    desktop="$out/share/applications/${appId}.desktop"
    desktop-file-validate "$desktop"
    for mime in text/markdown text/x-markdown; do
      grep -q "^MimeType=.*$mime;" "$desktop"
    done
    grep -qx "Exec=md-viewer %f" "$desktop"
    grep -qx "Icon=${appId}" "$desktop"

    runpath="$(patchelf --print-rpath "$out/bin/md-viewer")"
    for lib in ${lib.concatMapStringsSep " " (l: "${lib.getLib l}/lib") dlopenLibraries}; do
      case ":$runpath:" in
        *":$lib:"*) ;;
        *) echo "missing $lib in RUNPATH: $runpath" >&2; exit 1 ;;
      esac
    done

    "$out/bin/md-viewer" --version | grep -F ${lib.escapeShellArg version}

    runHook postInstallCheck
  '';

  meta = with lib; {
    description = "Fast, lightweight markdown viewer with LaTeX math, mermaid diagrams, tabs and live reload";
    homepage = "https://github.com/aydiler/md-viewer";
    changelog = "https://github.com/aydiler/md-viewer/blob/v${version}/CHANGELOG.md";
    license = licenses.mit;
    maintainers = [ "jacekszymanski" ];
    platforms = platforms.linux ++ platforms.darwin;
    mainProgram = "md-viewer";
  };
}

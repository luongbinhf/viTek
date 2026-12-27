{ lib
, stdenv
, cmake
, ninja
, pkg-config
, rustPlatform
, cargo
, rustc
, fcitx5
}:

stdenv.mkDerivation rec {
  pname = "fcitx5-vitek";
  version = "20261128.1.001";

  src = ../../../..;

  nativeBuildInputs = [
    cmake
    ninja
    pkg-config
    cargo
    rustc
  ];

  buildInputs = [
    fcitx5
  ];

  buildPhase = ''
    runHook preBuild
    cargo build --release --offline --manifest-path CoreRust/Cargo.toml -p vitek-core
    cmake -S Apps/linux/fcitx5-vitek -B build -G Ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX=$out \
      -DVITEK_BUILD_FCITX5_ADDON=ON \
      -DVITEK_CORE_LIB_DIR=$PWD/CoreRust/target/release
    cmake --build build
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    cmake --install build
    runHook postInstall
  '';

  meta = with lib; {
    description = "Modern Vietnamese input method (Telex/VNI) for Fcitx5 powered by viTek Rust core";
    homepage = "https://github.com/luongbinhf/viTek";
    license = licenses.mit;
    platforms = platforms.linux;
  };
}

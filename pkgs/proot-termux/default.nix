# Copyright (c) 2019-2024, see AUTHORS. Licensed under MIT License, see LICENSE.

{ stdenv
, fetchFromGitHub
, talloc
, static ? true
, outputBinaryName ? "proot-static"
}:

stdenv.mkDerivation {
  pname = "proot-termux";
  version = "5.1.107.104-launcher";

  src = fetchFromGitHub {
    repo = "proot";
    owner = "termux";
    rev = "c0b2d098469a64a88c0a7e240b1a1dc252988cdb";
    sha256 = "sha256-lJFKbh5yTBZuXEkvb/dwWI1YtWnvUjNmvE4QEZ2DLfE=";
  };

  # ashmem.h is rather small, our needs are even smaller, so just define these:
  preConfigure = ''
    mkdir -p fake-ashmem/linux; cat > fake-ashmem/linux/ashmem.h << EOF
    #include <linux/limits.h>
    #include <linux/ioctl.h>
    #include <string.h>
    #define __ASHMEMIOC 0x77
    #define ASHMEM_NAME_LEN 256
    #define ASHMEM_SET_NAME _IOW(__ASHMEMIOC, 1, char[ASHMEM_NAME_LEN])
    #define ASHMEM_SET_SIZE _IOW(__ASHMEMIOC, 3, size_t)
    #define ASHMEM_GET_SIZE _IO(__ASHMEMIOC, 4)
    EOF
    substituteInPlace src/arch.h --replace \
      '#define HAS_LOADER_32BIT true' \
      ""
    ! (grep -F '#define HAS_LOADER_32BIT' src/arch.h)

    # The tarball has no .git, so the makefile's git-describe stamping never
    # runs and every build reports the ancient proot.h fallback "5.1.0".
    # Stamp the real termux release plus a marker for the launcher patches.
    substituteInPlace src/cli/proot.h --replace \
      '#define VERSION "5.1.0"' \
      '#define VERSION "5.1.107.104-launcher"'
    grep -F '#define VERSION "5.1.107.104-launcher"' src/cli/proot.h
  '';
  buildInputs = [ talloc ];
  patches = [
    ./detranslate-empty.patch
    ./tcgets2-termios2-translate.patch
    ./at-phdr-covering-segment.patch
  ];
  makeFlags = [ "-Csrc" "V=1" ];
  CFLAGS = [ "-O3" "-I../fake-ashmem" ] ++
    (if static then [ "-static" ] else [ ]);
  LDFLAGS = if static then [ "-static" ] else [ ];
  preInstall = "${stdenv.cc.targetPrefix}strip src/proot";
  installPhase = "install -D -m 0755 src/proot $out/bin/${outputBinaryName}";
}

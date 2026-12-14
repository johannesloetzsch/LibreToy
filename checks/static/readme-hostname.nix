# README + HOSTNAME payload check for every initrd variant.
#
# Each initrd must carry the 3x3 README (heading + its own entry name) and an
# `/etc/hostname` equal to the GRUB entry name. The initrd formats differ:
# - busybox / lean-systemd: uncompressed prepend cpio, zstd tail
# - nixos-systemd: whole-file zstd (concatenated cpio archives)
# The splitter (below) parses newc cpio records directly and follows archive
# boundaries, so it does not depend on the compressor or archive count.
{ pkgs }:
let
  inherit (pkgs) lib;

  variants = import ../../modules/libretoy/live/variants.nix { inherit pkgs; };

  splitter = pkgs.writeText "extract-readme-hostname.pl" ''
    use strict;
    use warnings;
    my $root = $ARGV[0];
    $root =~ s{/+$}{};
    local $/;
    my $d = <STDIN>;
    my $len = length $d;
    sub align4 { my $x = shift; return ($x + 3) & ~3; }

    # Offset mode: byte after the first archive's TRAILER!!!. NixOS initrds
    # are prepend cpio + zstd main archive; the caller decompresses the tail
    # when the payload was not in the prepend.
    if (defined $ARGV[1] && $ARGV[1] eq "--offset") {
      my $p = 0;
      while ($p + 110 <= $len) {
        my $magic = substr($d, $p, 6);
        last unless $magic eq "070701" or $magic eq "070702";
        my $fs = hex(substr($d, $p + 54, 8));
        my $ns = hex(substr($d, $p + 94, 8));
        my $name = substr($d, $p + 110, $ns - 1);
        my $dataoff = align4($p + 110 + $ns);
        if ($name eq "TRAILER!!!") {
          my $end = align4($dataoff);
          # NixOS' prepend archives may carry a few alignment bytes before
          # the zstd main archive; land exactly on its magic.
          for my $pad (0 .. 15) {
            my $p2 = $end + $pad;
            if (substr($d, $p2, 4) eq "\x28\xb5\x2f\xfd") { print "$p2\n"; exit 0; }
          }
          print "$end\n"; exit 0;
        }
        $p = align4($dataoff + $fs);
      }
      exit 1;
    }

    # Pass 1: index every entry. NixOS keeps /README and /etc/hostname as
    # symlinks into the store, and the target is a regular file in a later
    # archive of the same initrd. Resolve against this index, never against
    # the host store (which the sandbox may not even contain).
    my %idx;
    my $pos = 0;
    while ($pos + 110 <= $len) {
      my $magic = substr($d, $pos, 6);
      last unless $magic eq "070701" or $magic eq "070702";
      my $fs = hex(substr($d, $pos + 54, 8));
      my $ns = hex(substr($d, $pos + 94, 8));
      my $name = substr($d, $pos + 110, $ns - 1);
      my $dataoff = align4($pos + 110 + $ns);
      if ($name eq "TRAILER!!!") { $pos = align4($dataoff); next; }
      $pos = align4($dataoff + $fs);
      my $rel = $name;
      $rel =~ s{^\./}{};
      $rel =~ s{^/}{};
      $idx{$rel} = [ $dataoff, $fs ];
    }

    # Pass 2: extract the payload files, following store symlinks.
    $pos = 0;
    while ($pos + 110 <= $len) {
      my $magic = substr($d, $pos, 6);
      last unless $magic eq "070701" or $magic eq "070702";
      my $mode = hex(substr($d, $pos + 14, 8));
      my $fs = hex(substr($d, $pos + 54, 8));
      my $ns = hex(substr($d, $pos + 94, 8));
      my $name = substr($d, $pos + 110, $ns - 1);
      my $dataoff = align4($pos + 110 + $ns);
      my $data = substr($d, $dataoff, $fs);
      if ($name eq "TRAILER!!!") { $pos = align4($dataoff); next; }
      $pos = align4($dataoff + $fs);
      my $rel = $name;
      $rel =~ s{^\./}{};
      $rel =~ s{^/}{};
      next unless $rel eq "README" or $rel eq "etc/hostname";
      my $path = "$root/$rel";
      my ($dir) = $path =~ m{^(.*)/[^/]+$};
      system("mkdir", "-p", $dir) unless -d $dir;
      my $type = $mode & 0170000;
      if ($type == 0120000) {
        my $target = $data;
        $target =~ s/\0.*//s;
        my $key = $target;
        $key =~ s{^/}{};
        if (exists $idx{$key}) {
          $data = substr($d, $idx{$key}->[0], $idx{$key}->[1]);
        } else {
          die "$rel -> $target: target not found in this initrd\n";
        }
      }
      open my $o, ">", $path or die "cannot write $path: $!\n";
      binmode $o;
      print $o $data;
      close $o;
    }
  '';

  checkOne = v: ''
    echo "== ${v.name}"
    root="$(pwd)/root-${v.name}"
    rm -rf "$root"
    mkdir -p "$root"
    initrd=${v.initrd}/libretoy/boot/initrd
    # cpio magic is ASCII ("070701"); compare six raw characters, not hex.
    magic=$(head -c6 "$initrd")
    head4=$(od -An -tx1 -N4 "$initrd" | tr -d ' \n')
    case "$magic" in
      070701|070702)
        # Prepend cpio (busybox/lean-systemd); the zstd tail starts after the
        # first trailer and is ignored by the splitter.
        cat "$initrd" | perl ${splitter} "$root"
        ;;
      *)
        case "$head4" in
          28b52ffd)
            zstd -dc "$initrd" | perl ${splitter} "$root"
            ;;
          1f8b*)
            gzip -dc "$initrd" | perl ${splitter} "$root"
            ;;
          *)
            echo "unknown initrd format for ${v.name}: magic='$magic' head=$head4" >&2
            exit 1
            ;;
        esac
        ;;
    esac

    # NixOS stage1 initrds carry our prepend cpio first, then the zstd main
    # archive (README + hostname live there). The first pass above only sees
    # the prepend; retry on the decompressed remainder when needed.
    if [ ! -f "$root/README" ]; then
      off=$(perl ${splitter} "$root" --offset < "$initrd" || true)
      if [ -n "$off" ]; then
        tail -c +$((off + 1)) "$initrd" | zstd -dc 2>/dev/null | perl ${splitter} "$root" || true
      fi
    fi

    test -f "$root/README" || {
      echo "${v.name}: missing /README in initrd" >&2
      exit 1
    }
    grep -Fxq 'image-full (3x3) — README' "$root/README" || {
      echo "${v.name}: README heading missing" >&2
      sed -n '1,5p' "$root/README" >&2 || true
      exit 1
    }
    grep -Fxq 'This initrd: ${v.name}' "$root/README" || {
      echo "${v.name}: README does not name this initrd" >&2
      exit 1
    }
    test -f "$root/etc/hostname" || {
      echo "${v.name}: missing /etc/hostname in initrd" >&2
      exit 1
    }
    got=$(tr -d '\n' < "$root/etc/hostname")
    test "$got" = '${v.name}' || {
      echo "${v.name}: hostname '$got' != '${v.name}'" >&2
      exit 1
    }
    echo "   README+hostname ok"
  '';
in
{
  static-image-full-readme-hostname = pkgs.runCommand "static-image-full-readme-hostname" {
    nativeBuildInputs = with pkgs; [ perl zstd gzip coreutils gnugrep ];
  } ''
    work=$(mktemp -d)
    cd "$work"
    ${lib.concatMapStringsSep "\n" checkOne variants}
    echo "all ${toString (builtins.length variants)} initrds carry README + hostname"
    touch $out
  '';
}

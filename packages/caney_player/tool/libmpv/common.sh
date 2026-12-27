# The pins: reading, fetching, checking and unpacking them. Sourced, with HERE set to this folder.
PINS=$HERE/pins

# name version use licence sha256 address archives licence-files
pins() { grep -Ev '^[[:space:]]*(#|$)' "$PINS"; }

# The name a pin is kept under: addresses end in names like v1.0.tar.gz.
file_of() { # name version address
    case $3 in
        *.tar.gz) echo "$1-$2.tar.gz" ;;
        *.tar.xz) echo "$1-$2.tar.xz" ;;
        *) echo "$1" ;;
    esac
}

pin_file() { # name
    pins | awk -v n="$1" '$1 == n { print $2, $6 }' | { read -r version address && file_of "$1" "$version" "$address"; }
}

# Fetches into the folder what is not there, and checks every file, fetched now or before.
fetch_pins() { # folder
    pins | while read -r name version _ _ sha256 address _ _; do
        file=$1/$(file_of "$name" "$version" "$address")
        if [ ! -f "$file" ]; then
            echo "fetching $name $version"
            curl -fsSL --retry 5 --retry-all-errors -o "$file.part" "$address"
            mv "$file.part" "$file"
        fi
        echo "$sha256  $file" | sha256sum -c --quiet - || { echo "$file is not what the pins name" >&2; exit 1; }
    done
}

# Every file of the folder against its pin, with no network.
check_pins() { # folder
    pins | while read -r name version _ _ sha256 address _ _; do
        file=$1/$(file_of "$name" "$version" "$address")
        echo "$sha256  $file" | sha256sum -c --quiet - || { echo "$file is missing or changed: run the fetch step" >&2; exit 1; }
    done
}

# Unpacks a pin's archive without its top folder, and applies the patches named for it.
unpack() { # name downloads folder
    mkdir -p "$3"
    tar -xf "$2/$(pin_file "$1")" -C "$3" --strip-components=1 --no-same-owner
    for patch in "$HERE/patches/$1"-*.patch; do
        [ -f "$patch" ] || continue
        patch -d "$3" -p1 --no-backup-if-mismatch -i "$patch"
    done
}

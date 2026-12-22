cc=$(realpath "$1")
mkdir -p "$cc/bin"
for t in strip as ld.bfd;do
 n=${t%.bfd}
 cat > "$cc/bin/$n" <<SH
#!/bin/bash
ld="$cc/usr/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2"
exec "\$ld" --library-path "$cc/usr/lib/x86_64-linux-gnu" "$cc/usr/bin/x86_64-linux-gnu-$t" "\$@"
SH
done
cat > "$cc/bin/gcc" <<SH
#!/bin/bash
exec "$cc/usr/bin/x86_64-linux-gnu-gcc-13" --sysroot="$cc" -B"$cc/bin/" "\$@"
SH
chmod +x "$cc/bin/"*
export PATH="$cc/bin:$PATH"

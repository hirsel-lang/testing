# Loopback example server

From this directory, build with Direct, then start the binary **in the built web directory**.
The read-only grant resolves at startup. The optional port defaults to 8787. Port 0
asks the kernel to choose. The first stdout line gives the actual port.

```
hirsel build . --frozen --grant ReadOnlyDir=. --grant 'Net=Listen 127.0.0.1/32 0-65535' --grant Tasks --grant Stderr --grant Clock --grant Stdout -o serve
```

From the example's dist directory run `/absolute/path/to/serve 8788`.
The root maps to index.html. The server serves regular files with no-cache,
rejects hidden names and symlinks, and never lists directories.
MIME lookup uses hirsel-lang/mime 937d843eae7cf735e757998a7888f0db07dec719
(MIT, see MIME-LICENSE), packed offline as mime.hpkg. The browser examples
override script, WGSL and font types.

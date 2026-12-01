# Easy Minecraft Server Installer

A small Bash/batch installer that creates a ready-to-run Minecraft server in a new folder. It asks for a name, version, mod loader, and memory, then downloads the official files.

## Quick start

Linux:

```bash
chmod +x install-server.sh
./install-server.sh
```

Show help without installing: `./install-server.sh --help`.

Do not run installation as root; the installer refuses it. Inspection modes are read-only.

Windows:

```bat
install-server.bat
```

Show help without installing: `install-server.bat --help`.

Start the server:

```bash
cd <server-name>
./run.sh
```

On Windows, use `run.bat` instead.

The installer writes `install-server-<server-name>.log` in the server folder. Forge/NeoForge also create their own installer logs.

## Command-line options

v1.7.2 supports non-interactive installs, updates, validation, discovery, and JSON output. Examples use Linux; replace `./install-server.sh` with `install-server.bat` on Windows:

```bash
./install-server.sh \
  --name my-server \
  --server-dir /srv/minecraft/my-server \
  --version 1.21.11 \
  --modloader vanilla \
  --memory 4 \
  --accept-eula \
  --yes \
  --non-interactive
```

- `--name`, `--version`, `--modloader`, and `--memory` skip the matching prompts.
- `--server-dir DIR` (or `--path DIR`) chooses the target folder; without it, the folder is `./NAME`.
- `--accept-eula` accepts the Minecraft EULA without prompting and is required for non-interactive installs.
- `--yes` auto-confirms creation and allows the local JDK download.
- `--accept-jdk` allows only the local JDK download.
- `--non-interactive` never prompts and requires all four install options plus `--accept-eula`.
- `--option=value` also works; aliases include `--loader`, `--ram`, and `--path`.
- Non-interactive mode is automatic when `--json` is used or when all required options and `--accept-eula` are provided. Linux also detects a non-terminal stdin.
- Run it from the directory where the server folder should be created unless `--server-dir` is set.

Inspect without installing:

```bash
./install-server.sh --check --version 1.21.11 --modloader fabric
./install-server.sh --resolve-only --version 1.21.11 --modloader fabric --json
./install-server.sh --list-versions
./install-server.sh --list-loaders --json
```

- `--check` / `--dry-run` resolves the JAR, checks Java, target folder, and disk space.
- `--resolve-only` resolves the version, loader, JAR, URL, SHA-1, and required Java only.
- `--list-versions` and `--list-loaders` do not use the network.
- `--json` emits one JSON object on stdout; human logs and warnings go to stderr.
- `-q`, `--quiet` suppresses normal human output.
- `--no-color` disables colors; the `NO_COLOR` environment variable is also honored.
- Cancellation with Ctrl-C or SIGTERM cleans up temporary files and exits with `130` or `143`.

Update an existing server without a backup:

```bash
./install-server.sh \
  --update \
  --server-dir /srv/minecraft/my-server \
  --version 1.21.11 \
  --modloader neoforge
```

- `--update` requires an existing folder and `--version`/`--modloader`.
- It preserves `world/`, `server.properties`, mods/plugins, `eula.txt`, and logs.
- It replaces the managed server JAR and regenerates `run.sh` (Linux) or `run.bat` (Windows); for Forge/NeoForge it downloads and runs the new installer.
- Memory is read from `run.sh` (Linux) or `run.bat` (Windows), or from `user_jvm_args.txt`, unless `--memory` is supplied.
- There is no backup and no EULA prompt during an update.

Exit codes: `0` success, `2` usage, `3` unsupported version/loader, `4` network, `5` checksum, `6` Java, `7` filesystem, `8` target conflict (exists for install, missing for update), `130` cancelled/SIGINT, `143` SIGTERM.

Run `./install-server.sh --help` or `install-server.bat --help` for the full list. On Windows, use `install-server.bat` with the same options; replace `--server-dir /path` with a Windows path.

## Requirements

- **Linux:** `bash`, `curl`, `tar`, a non-root user for installation/update, and HTTPS access.
- **Windows:** Windows 10/11, `curl.exe`, and PowerShell 5.1.
- **Java:** 17/21/25 depending on the Minecraft version. If Java is missing or too old, the installer can download a local Temurin JDK.

The automatic JDK download supports x64 and aarch64.

## Versions

- **Linux and Windows:** Minecraft `1.18.2` to `26.x`; older versions and snapshots are excluded.

Loaders: Vanilla, Fabric, Forge, and NeoForge. Unsupported loader/version combinations stop with a clear error.

## Java

The installer uses the system Java when it is recent enough. Otherwise, it offers a local Temurin JDK:

- Linux: Java 17, 21, or 25, extracted to `<server>/.jdk`
- Windows: Java 17, 21, or 25, extracted to `<server>\.jdk\home`
- Used only by that server; nothing is installed system-wide
- Deleted with the server folder, not with `world/` alone
- Verified with SHA-256

If you decline the JDK download, the installer cancels.

## Security

- Downloads come from official HTTPS sources; both installers reject non-HTTPS URLs and redirects.
- Server files are checked with SHA-1 when the source provides one.
- No `sudo`; Linux installation and update refuse root. Installation writes to the new server folder and a temporary directory; update also rewrites the existing server files. Inspection modes only use a temporary directory.
- Installation asks for EULA acceptance and writes `eula=true` only after acceptance; updates keep the existing `eula.txt`.
- Forge/NeoForge installers run locally. Only use trusted mods and plugins.

## Disclaimer

This is an unofficial community tool. It is not affiliated with Mojang, Microsoft, FabricMC, MinecraftForge, NeoForged, or Adoptium.

## License

This project is licensed under the MIT License. Feel free to use, modify, and distribute it!

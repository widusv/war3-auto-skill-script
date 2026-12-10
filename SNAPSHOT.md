# Version-control snapshot

- Snapshot date: 2026-11-30
- Target game build: Warcraft III: The Frozen Throne 1.27b (1.27.0.52240)
- Skill table: 287 entries
- Local generated `Blizzard_patched.j`: 724,443 bytes, MD5 `33aaf7cae1a813fadea2812be4ac29c7`
- The share copy was verified locally to have the same size and MD5.

This repository tracks the maintained JASS source, skill-rule/build scripts, validation tools, project handoff notes, and installer source scripts. It deliberately does **not** publish MPQ archives, original or patched `Blizzard.j` game scripts, extracted game data, map files, or original MPQ backups. Those remain in the local workspace. As a result, this public source snapshot is not a self-contained game installer; the excluded local game inputs are needed to reproduce the generated game script.

Future source/rule changes should be committed as separate, descriptive commits on `main` so they can be reviewed and reverted independently.


## Installable release history

As requested on 2026-12-10, each completed update also publishes a tagged GitHub Release with a verified installer ZIP. The source repository continues to exclude local game inputs and personal MPQ backups. Release ZIPs include the generated script required by the installer, version/commit metadata and SHA256 hashes. To restore a particular version, download its ZIP and run its installer with Warcraft closed.

Release packaging and publication are maintained in `_aicast/release.py`.

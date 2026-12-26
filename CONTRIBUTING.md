# Contributing to Facet

Facet is a small app for one camera, maintained by one person in their spare time. Bug reports, tries on other Macs and small pull requests are welcome.

## Without writing code

- **Something does not work**: [open an issue](https://github.com/Pilok/facet/issues/new/choose). The form asks for what is needed to understand it.
- **Facet works for you on an Intel Mac, on macOS 14, 15 or 26, or with another C1**: say so in an issue. So far it has been tried with one C1, on Apple silicon and macOS 27.3.

## With code

For anything bigger than a fix, open an issue first, so that nobody works for nothing.

1. Fork the repository and work on a branch.
2. Run `swift test`. No camera is needed. The same tests run on GitHub for each pull request, on Apple silicon and Intel.
3. If the menu changes, run `scripts/render-menu.sh all`, look at the images in `dist/menu` and add one to the pull request.
4. In `Sources/FacetCore`, write the test first.
5. Put every new text in both `en.lproj` and `fr.lproj`. If you do not speak French, say so in the pull request.
6. Add a line to `CHANGELOG.md` for what a user can see.
7. Say what you tried on a real C1, and what you could not try.

`docs/architecture.md` explains how the parts fit together. `AGENTS.md` lists what the menu must keep; it is written for coding agents and useful to everyone. You may use one: say so, and read what it wrote before you send it.

## Do not risk the camera

These rules have no exception. A pull request that breaks one is not merged.

- No request to Extension Unit 4. What its controls do is not documented, and writing to them could damage the camera.
- No `GET_DEF` request. On the C1 it writes the factory value.
- Every write goes through `ApplyScheduler`.

`docs/uvc-control-map.md` holds what was measured.

## Never commit

- your presets, the serial number of your camera, a signing identity or an Apple team ID;
- a file, a logo or a picture that comes from Opal or another brand.

Contributions are published under the MIT License of the project.

# Releases

`release.yml` publishes only stable `MAJOR.MINOR.PATCH` tags:

| Product | Tag | Update feed |
| --- | --- | --- |
| Dial | `v1.2.3` | `releases/latest/download/appcast.xml` |
| The Phonebook | `phonebook-v1.2.3` | `releases/download/feeds/phonebook.xml` |
| Dial for Krita | `krita-v1.2.3` | `releases/download/feeds/krita.xml` |
| Dial for DaVinci Resolve | `resolve-v1.2.3` | `releases/download/feeds/resolve.xml` |

Adapter releases and the permanent `feeds` release are explicitly non-latest. Every product has a distinct archive name and its appcast is rejected unless it contains exactly that archive. Pre-release/build suffixes are rejected before signing or publishing.

## Repository setup

Configure these Actions secrets:

- `APPLE_DEVELOPER_ID_CERTIFICATE_BASE64`: base64-encoded Developer ID Application `.p12`
- `APPLE_DEVELOPER_ID_CERTIFICATE_PASSWORD`
- `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID`
- `APPLE_NOTARY_PRIVATE_KEY_BASE64`: base64-encoded App Store Connect `.p8`
- `SPARKLE_PRIVATE_ED_KEY`
- `SPARKLE_PUBLIC_ED_KEY`: must equal `SUPublicEDKey` in `Config/Updates.plist` and adapter update plists

Give Actions read/write workflow permission for repository contents and restrict creation of the four tag patterns to release maintainers. The certificate must sign all app targets and embedded helpers. The notarization key needs only notarization access.

## Procedure

1. Run **Release** manually with `dry_run` enabled. This needs no signing secrets, runs tooling tests, validates the stable tag/product plan, and uploads the planned catalog patch.
2. Update the product's marketing version and, for adapters, merge the uploaded `catalog-update.json` `catalogPatch` into `Dial/Resources/AdapterCatalog.json`.
3. Create and push the matching tag from the reviewed commit. A tag run archives and exports the app with Developer ID, notarizes and staples it, verifies Gatekeeper, signs the archive and feed with Sparkle, then creates a stable GitHub release.
4. Confirm the signed-release artifact and the feed URL. Do not mark adapter releases or `feeds` as latest.

A non-dry manual run is supported only when the matching tag already exists. Existing version releases are never overwritten; only the three assets on the permanent `feeds` release are replaced.

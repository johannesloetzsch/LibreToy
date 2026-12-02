# Flake check for the documentation site: asserts that the built tree (`docs`)
# contains every page it should — and nothing it should not.
{ pkgs, docs }:
let
  arc42 = [
    "01-introduction-and-goals"
    "02-architecture-constraints"
    "03-context-and-scope"
    "04-solution-strategy"
    "05-building-block-view"
    "06-runtime-view"
    "07-deployment-view"
    "08-cross-cutting-concepts"
    "09-architecture-decisions"
    "10-quality-requirements"
    "11-risks-and-technical-debts"
    "12-glossary"
  ];

  expected =
    [
      "index.html"
      "docs/technical/image-artifacts/index.html"
      "docs/arc42/index.html"
    ]
    ++ map (n: "docs/arc42/${n}/index.html") arc42;
in
pkgs.runCommand "libretoy-docs-check" { } ''
  ${pkgs.lib.concatMapStrings (p: ''
    if [ ! -e ${docs}/${p} ]; then
      echo "missing page: ${p}" >&2
      exit 1
    fi
  '') expected}

  # Theme assets must survive the build ...
  if [ ! -d ${docs}/assets ]; then
    echo "theme assets are missing" >&2
    exit 1
  fi

  # ... while the mkdocs config itself must not leak into the site.
  if [ -e ${docs}/docs/mkdocs.yml ]; then
    echo "config leaked into the site" >&2
    exit 1
  fi

  # Code directories are not part of the site (docs_dir is the repo root).
  for d in src modules lib checks; do
    if [ -e ${docs}/$d ]; then
      echo "$d leaked into the site" >&2
      exit 1
    fi
  done

  # The pinned Mermaid bundle must ship, injected after the mkdocs build.
  if [ ! -e ${docs}/docs/javascripts/mermaid.min.js ]; then
    echo "mermaid bundle is missing" >&2
    exit 1
  fi

  # ... and the custom fence must turn a ```mermaid block into a diagram.
  if ! grep -q 'class="mermaid"' ${docs}/docs/technical/image-artifacts/index.html; then
    echo "mermaid diagram did not render in image-artifacts" >&2
    exit 1
  fi

  touch "$out"
''

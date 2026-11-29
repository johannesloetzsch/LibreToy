# The Python environment for the documentation site.
{ pkgs }:
pkgs.python3.withPackages (ps: [
  ps.mkdocs
  ps.mkdocs-material
])

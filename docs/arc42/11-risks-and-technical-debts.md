# Risks and Technical Debts {#section-technical-risks}

## Technical Debts {#_technical_debts}

| Debt | Reason | Consequence |
| --- | --- | --- |
| A separate solution for repartitioning on the device | disko does not cover it | it has to be maintained alongside disko |

## Current State {#_current_state}

This is how things stand today. It is expected to change; once it has, the
entries leave this chapter.

| Item | Today |
| --- | --- |
| Initrd service | A half-finished Bash proof of concept. |
| Building the images | Requires an installed NixOS system. |
| ZFS pool in the image | An experiment; it belongs to yoloOS and nixos-genode-hybrid. |

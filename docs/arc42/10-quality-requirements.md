# Quality Requirements {#section-quality-scenarios}

## Quality Requirements Overview {#_quality_requirements_overview}

| Priority | Goal | Expectation |
| --- | --- | --- |
| 1 | Reproducibility | Builds from the same inputs produce identical images. |
| 2 | Boot compatibility | The same stick boots on BIOS and on UEFI machines. |
| 3 | Minimal footprint | The minimal image stays as small as possible. |

## Quality Scenarios {#_quality_scenarios}

| # | Goal | Scenario | Verification |
| --- | --- | --- | --- |
| Q1 | Reproducibility | Two systems build from the same inputs; the resulting images are identical. | The hash of each release is stored in the repository; the CI recomputes it at build time. |
| Q2 | Boot compatibility | The same stick boots on a BIOS machine and on a UEFI machine. | Automated NixOS VM tests. |
| Q3 | Minimal footprint | The minimal image stays as small as possible. | Checked through the partition sizes. |

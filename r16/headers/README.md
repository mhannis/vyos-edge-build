# Matching VPP development packages

The two unmodified amd64 development packages here were originally served from the [VyOS rolling VPP pool](https://packages.vyos.net/repositories/rolling/pool/main/v/vpp/). That pool has since replaced this revision. Both hashes were in the [original public manifest](../../kit/inputs.sha256) before this mirror was added.

| File | Upstream filename |
|---|---|
| libvppinfra-dev.deb | libvppinfra-dev_25.10.0-81~vyos20261212015742.0d4764383_amd64.deb |
| vpp-dev.deb | vpp-dev_25.10.0-81~vyos20261212015742.0d4764383_amd64.deb |

The build verifies the original package hashes, the reconstructed archive, the signed base and the installed VPP version. It extracts the development files into a temporary compile tree. They are never installed on the runner or added as packages to the image.

The VPP development headers include FD.io's public TLS test fixture. It is identical to src/vnet/tls/tls_test.h in the locked upstream source. It is unrelated to any router or service credentials.

Copyright 2015 Cisco and/or its affiliates and others. See the included [Apache License 2.0](LICENSE) and the notices in each package. [Upstream VPP source](https://github.com/FDio/vpp/tree/a7cd1df3480f9776a09df773550b4c499f49d3d8).

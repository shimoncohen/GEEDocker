#!/bin/bash
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

### Stop running containers ###

bash removeContainer.sh servercontainer

bash removeContainer.sh fusioncontainer

### Remove images ###

# Remove server
bash removeImage.sh geeserver

# Remove fusion
bash removeImage.sh geefusion

# Remove tutorial
bash removeImage.sh fusiontutorial

# Remove fusion-ssh
bash removeImage.sh geefusion-ssh

# Remove tests
bash removeImage.sh geetest

# Remove build
bash removeImage.sh geebuild

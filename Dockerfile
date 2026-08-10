# DocuGen WAN worker image — download-on-first-boot model provisioning on top of
# the official RunPod ComfyUI template (CUDA 12.8).
#
# CUDA 12.8 (not 13.0): 4090-class RunPod hosts run NVIDIA driver 550.xx
# (CUDA 12.8). torch built for cu130 requires driver >= 570 and crashes ComfyUI
# startup on these hosts. Models are NOT baked — boot-models.sh downloads the 4
# WAN weights (~30GB) to the persistent /workspace disk on first boot if
# missing, then execs the stock /start.sh.
FROM runpod/comfyui:cuda12.8

# aria2 for parallel multi-connection downloads (5-10x faster than wget single stream)
RUN apt-get update && apt-get install -y --no-install-recommends aria2 && rm -rf /var/lib/apt/lists/*

COPY docker/boot-models.sh /opt/wan/boot-models.sh
RUN chmod +x /opt/wan/boot-models.sh

# boot-models.sh provisions WAN models, then execs /start.sh (ComfyUI + SSH + Jupyter)
ENTRYPOINT ["/opt/wan/boot-models.sh"]
#!/bin/sh
# zswap needs a real swap device to sit in front of; without one, use zram instead
if [ -n "$(swapon --noheadings --show=NAME)" ]; then
	# cap the compressed pool at ~48MB
	MEM_KB=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
	echo $((48 * 1024 * 100 / MEM_KB)) > /sys/module/zswap/parameters/max_pool_percent
	# swap readahead fills RAM with unmapped swap cache pages, and the watermark boost wastes ~4MB
	sysctl -q vm.page-cluster=0 vm.watermark_boost_factor=0 vm.swappiness=100
	# keep more free (and contiguous) memory around, large allocations like USB NIC RX buffers otherwise OOM
	sysctl -q vm.min_free_kbytes=3072 vm.watermark_scale_factor=50 vm.compaction_proactiveness=50
	echo 0 > /sys/kernel/mm/swap/vma_ra_enabled
	echo 1 > /sys/module/zswap/parameters/enabled
else
	echo 0 > /sys/module/zswap/parameters/enabled
	modprobe zram
fi

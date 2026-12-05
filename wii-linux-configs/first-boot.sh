#!/bin/sh
# Wii Linux first boot setup: grow the root partition and filesystem to
# fill the disk.  Runs early (before local-fs.target), on the live root.
MARKER=/var/lib/wii-linux/first-boot.done

log() {
	echo "wii-linux-first-boot: $*"
}

done_() {
	touch "$MARKER"
	exit 0
}

# Resolve the root block device via major:minor; the name in /proc/mounts
# can be /dev/root, PARTUUID=..., etc, and is useless on its own
MAJMIN=$(findmnt -no MAJ:MIN / | tr -d ' ')
SYS="/sys/dev/block/$MAJMIN"
if [ -z "$MAJMIN" ] || [ ! -e "$SYS" ]; then
	log "unable to identify the root block device, will retry next boot"
	exit 1
fi

if [ ! -f "$SYS/partition" ]; then
	log "root is not a plain partition, nothing to do"
	done_
fi

PARTNUM=$(cat "$SYS/partition")
REAL=$(readlink -f "$SYS")
PARTNAME=$(basename "$REAL")
DISKNAME=$(basename "$(dirname "$REAL")")
PART="/dev/$PARTNAME"
DISK="/dev/$DISKNAME"

# udev may not have created the nodes yet this early
i=0
while [ ! -b "$PART" ] || [ ! -b "$DISK" ]; do
	i=$((i + 1))
	if [ "$i" -gt 50 ]; then
		log "device nodes for $PART / $DISK never appeared, will retry next boot"
		exit 1
	fi
	sleep 0.1
done

log "root is $PART (partition $PARTNUM of $DISK)"
OLDSIZE=$(cat "$SYS/size")

# Make sure the root is writable before touching anything
if ! mount -o remount,rw / 2>/dev/null; then
	log "unable to remount / read-write, will retry next boot"
	exit 1
fi

# GPT keeps a backup header at the end of the disk; move it first so the
# free space is actually usable
if [ "$(blkid -o value -s PTTYPE "$DISK" 2>/dev/null)" = "gpt" ]; then
	sfdisk --relocate gpt-bak-std "$DISK" >/dev/null 2>&1
fi

# sfdisk only grows into free space directly after the partition, so this
# is a no-op if the partition isn't last or the disk is already full
if ! echo ", +" | sfdisk --no-reread --no-tell-kernel -q -N "$PARTNUM" "$DISK"; then
	log "sfdisk failed to resize the partition, skipping"
	done_
fi

# Tell the kernel about the new size (works on a mounted partition)
partx -u --nr "$PARTNUM" "$DISK" || partx -u "$DISK"

NEWSIZE=$(cat "$SYS/size")
if [ "$NEWSIZE" -le "$OLDSIZE" ]; then
	log "partition did not grow, nothing more to do"
	done_
fi
log "partition grown from $OLDSIZE to $NEWSIZE sectors"

FS_TYPE=$(blkid -o value -s TYPE "$PART")
case "$FS_TYPE" in
	ext2|ext3|ext4) resize2fs "$PART" ;;
	btrfs)          btrfs filesystem resize max / ;;
	xfs)            xfs_growfs / ;;
	*)              log "unsupported filesystem '$FS_TYPE', not resizing" ;;
esac

log "done"
done_

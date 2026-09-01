# altlinux-vision2-image-builder

## build

to install directly to a connected sdcard
```
sudo ./build.sh -d /dev/sdX
sudo ./build.sh -d /dev/mmcblkX
```

to create an image
```
truncate -s 8G image.raw
sudo losetup -Pf image.raw
sudo ./build.sh -d /dev/loopX
sudo losetup -d /dev/loopX
```

NOTE: default credentials are `root` / `altlinux`

## check build script for errors
```
shellcheck -x  build.sh
```

## compile dts
```
cd prereq/boot
dtc -I dts -O dtb -o jh7110-starfive-visionfive-2-v1.3b-8G.dtb jh7110-starfive-visionfive-2-v1.3b-8G.dts

## To decompile existing
#   dtc -I dtb -O dts some.dtb -o some.dts
#   dtc -I dtb -O dts /sys/firmware/fdt -o some.dts
#
## Please note that /sys/firmware/fdt contains serial numbers, MACs and other stuff specific to your board
```

## sources
- https://www.altlinux.org/StarFive_VisionFive_v2 --- contains guide for an older image
- https://github.com/starfive-tech/VisionFive2/issues/20#issuecomment-1374907916 --- a guide on fixing 8G board having only 4G MemTotal on Linux

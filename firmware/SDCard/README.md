## Raw SD Sector Tool

### Setup
Make the script executable
```
chmod +x sd_tool.py
```
Since the script access the raw device it needs to be run as root with 'sudo'


### Usage

#### Find and Unmount Your SD Card

Run diskutil list in Terminal to locate your SD card (look for (external, physical) and match the total size):

```diskutil list```

In this example your SD card is /dev/disk4. Unmount its partitions (do NOT eject it, or the /dev/rdisk4 node will disappear):

```diskutil unmountDisk /dev/disk2```

If you do not unmount the disk you will get an error:
``` 
OSError: [Errno 16] Resource busy: '/dev/rdisk4'
```

#### Run the Sctipt to Read and Write Sectors

Raw disk devices are owned by root on macOS, so run the script with sudo.

```
sudo ./sd_tool.py -h
usage: sd_tool.py [-h] device {read,write} ...

6502 Raw SD Sector Tool

positional arguments:
  device        Raw disk path (e.g., /dev/rdisk4)
  {read,write}
    read        Read sectors
    write       Write binary file to sectors

optional arguments:
  -h, --help    show this help message and exit
```

```sudo ./sd_tool.py /dev/rdisk4 ARG1 ARG2 ARG3```

Arguments
ARG1: Raw disk device (e.g.: /dev/rdisk4)
ARG2: Operation ' read | write '
ARG3: Starting sector (LBA)

For a **read** operation you have 2 optional arguments
-c : Number of sectors, defaults to 1
-out: Output binary file, prints hex to stdout if omitted

For a **write** operatiom only one required argument
-file : Path to binary file to write

#### Sample Usage
```
sudo ./sd_tool.py /dev/rdisk4 read 1 -c 2
sudo ./sd_tool.py /dev/rdisk4 write 10 monitor.bin
```
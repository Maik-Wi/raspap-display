# RaspAP 240x240 display

The script is the [stats.py](https://github.com/RaspAP/raspap-webgui/blob/master/app/pitft/stats.py) from [@billz](https://github.com/billz) for [RaspAP](https://github.com/RaspAP).
I have adapted it so that it displays the values from [stats.py](https://github.com/RaspAP/raspap-webgui/blob/master/app/pitft/stats.py) but on the display size of 240x240.


## Hardware
I bought a [1.3 inch display from AliExpress](https://aliexpress.com/item/1005001746881831.html). It is identical to the display from adafruit.
Here are a few technical values

| Feature      | Value                   |
|--------------|-------------------------|
| Voltage      | 3.3 v                   |
| Interface    | SPI                     |
| Driver       | st7789                  |
| Color        | full color              |
| TFT size     | 1.3" diagonal           |
| Dimensions   | 38.4mm x 30.8mm x 15mm  |
| Model number | Pi TFT1.3 inch v1.0     |


## Installation

1. Connect the display to your Raspberry Pi.
2. Enable the SPI interface using `raspi-config`. [^1]
3. Follow the Python Setup RGB Display Library instructions from Adafruit. [^2]

Alternatively, you can use the provided [installer.sh](installer.sh) script to automate the software installation and configure the display to start automatically on boot.

### Automated installation

Make sure RaspAP is already installed.

```bash
chmod +x installer.sh
sudo ./installer.sh
```

Reboot your Raspberry Pi if required.

```bash
sudo reboot
```

If you encounter any difficulties, you can also refer to the RaspAP wiki instructions for the 135x240 display. [^3]

[^1]: https://www.raspberrypi-spy.co.uk/2014/08/enabling-the-spi-interface-on-the-raspberry-pi/
[^2]: https://learn.adafruit.com/adafruit-mini-pitft-135x240-color-tft-add-on-for-raspberry-pi/python-setup
[^3]: https://github.com/RaspAP/raspap-webgui/wiki/Mini-PiTFT-stats-display/048299c05532544c9b202fd2f785865541634d01

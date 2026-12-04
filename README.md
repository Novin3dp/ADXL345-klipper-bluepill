# ADXL345 + Blue Pill Toggle برای Klipper

فعال/غیرفعال‌کردن include سنسور در printer.cfg با یک دکمه (HelixScreen، Mainsail، Fluidd یا Console)، بدون ویرایش دستی. مناسب وقتی ADXL345 روی Blue Pill فقط برای کالیبراسیون input shaper وصل می‌شود.

## نصب روی FlyOS-Fast (Fly Mini Pad) — فقط یک دستور

با SSH و کاربر root وارد Fly Mini Pad شوید و همین یک دستور را اجرا کنید:

    curl -fsSL https://raw.githubusercontent.com/Novin3dp/ADXL345-klipper-bluepill/claude/happy-dirac-0xibhm/install-flyos.sh | bash

نصب‌کننده به‌صورت خودکار:
- آخرین نسخه مخزن را در /data/novin3dp-adxl-toggle-source دریافت یا به‌روزرسانی می‌کند.
- FlyOS-Fast را تشخیص می‌دهد و از مسیر واقعی تنظیمات یعنی /usr/share/printer_data/config/printer.cfg استفاده می‌کند.
- فایل watcher را در /data/novin3dp-adxl-toggle/ نصب می‌کند.
- سرویس systemd را با کاربر root فعال می‌کند.
- پیش از ویرایش، از printer.cfg در /root/adxl-toggle-backups/ بکاپ می‌گیرد.
- فایل adxl345.cfg را فقط در صورت نبودن ایجاد می‌کند؛ فایل موجود را بازنویسی نمی‌کند.
- include سنسور را غیرفعال نگه می‌دارد تا زمان اتصال و تنظیم Blue Pill.
- فقط وقتی Moonraker یک وضعیت بی‌خطر و بدون پرینت را تأیید کند، Klipper را برای بارگذاری ماکروها ری‌استارت می‌کند.

**توجه:** این دستور فقط روی FlyOS-Fast و با دسترسی root اجرا می‌شود. برای نصب روی میزبان‌های معمولی Klipper، بخش بعدی را ببینید.

### بعد از نصب روی FlyOS

وضعیت سرویس:

    systemctl status adxl-toggle-watcher.service --no-pager

مشاهده لاگ:

    journalctl -u adxl-toggle-watcher.service -n 50 --no-pager

مسیر فایل تنظیمات سنسور:

    /usr/share/printer_data/config/adxl345.cfg

تا زمانی که Blue Pill را با Firmware مخصوص Klipper فلش و از طریق USB متصل نکرده‌اید، ENABLE_ADXL را اجرا نکنید. بعد از اتصال، شناسه را ببینید:

    ls -l /dev/serial/by-id/

مسیر usb-Klipper_stm32f103... را در مقدار serial: داخل adxl345.cfg قرار دهید. سپس از Console وضعیت را بررسی کنید و سنسور را فعال کنید.

حذف افزونه روی FlyOS:

    bash /data/novin3dp-adxl-toggle-source/uninstall.sh

حذف‌کننده فایل adxl345.cfg و include غیرفعال آن را نگه می‌دارد.

## نصب روی میزبان‌های معمولی Klipper

روی دستگاهی که Klipper و Moonraker دارد (Raspberry Pi و ...)، با کاربر معمولی (نه root):

    git clone https://github.com/Novin3dp/ADXL345-klipper-bluepill.git
    cd ADXL345-klipper-bluepill
    bash install.sh

نصب‌کننده مسیر printer.cfg را از مسیرهای رایج پیدا می‌کند (~/printer_data/config یا ~/klipper_config). برای مسیر دیگر:

    ADXL_PRINTER_CFG=/path/to/printer.cfg bash install.sh

قبل از ویرایش از تنظیمات بکاپ می‌گیرد. ماکروها در adxl_toggle.cfg قرار می‌گیرند و include آن پیش از بلوک SAVE_CONFIG به printer.cfg اضافه می‌شود. اگر adxl345.cfg وجود نداشته باشد، از روی قالب ساخته می‌شود؛ اگر وجود داشته باشد، بدون تغییر باقی می‌ماند.

## فلش و سیم‌کشی Blue Pill

اگر هنوز Blue Pill را فلش و سیم‌کشی نکرده‌اید، راهنمای docs/bluepill-setup.md را بخوانید.

تنظیمات پیشنهادی:
- MCU: STM32F103
- Communication: USB (PA11/PA12)
- SPI1 برای ADXL345
- PA4=CS، PA5=SCK، PA6=MISO، PA7=MOSI
- تغذیه سنسور: 3.3V

## استفاده

در Console یا با ویجت‌های HelixScreen (راهنما: docs/helixscreen-widget.md):

| ماکرو | کار |
|-------|-----|
| ENABLE_ADXL | فعال‌کردن include و درخواست firmware_restart |
| DISABLE_ADXL | غیرفعال‌کردن include و درخواست firmware_restart |
| ADXL_STATUS | گزارش وضعیت |

حین پرینت، Pause یا وقتی Moonraker نتواند وضعیت پرینت را تأیید کند، تغییر وضعیت رد می‌شود تا پرینت ناخواسته قطع نشود.

## نحوه کار

    ENABLE_ADXL / DISABLE_ADXL
            |
            v
    Moonraker gcode_store
            |
            v
    adxl_toggle_watcher.py
            |
            +-- بررسی وضعیت پرینت (fail-safe)
            +-- بکاپ و ویرایش printer.cfg
            +-- firmware_restart و انتظار برای Ready

## عیب‌یابی

    systemctl status adxl-toggle-watcher.service --no-pager
    journalctl -u adxl-toggle-watcher.service -n 50 --no-pager

- ADXL_TOGGLE_REFUSED: پرینتر در حال چاپ/Paused است یا وضعیت پرینت قابل تأیید نیست.
- خطای MCU بعد از Enable: اتصال USB و مقدار serial: در adxl345.cfg را بررسی کنید.
- وضعیت سرویس باید active (running) باشد.

## حذف روی Linux معمولی

    cd ~/ADXL345-klipper-bluepill && bash uninstall.sh

سرویس و ماکروهای toggle حذف می‌شوند؛ فایل adxl345.cfg و include آن دست‌نخورده می‌مانند.

## توسعه و تست

    python3 -m unittest discover -s tests -v

مجوز: MIT

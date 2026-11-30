#!/bin/sh
luna-send -n 1 luna://com.webos.appInstallService/dev/install \
'{"id":"com.sancho.cleaner","ipkUrl":"/media/developer/temp/com.sancho.cleaner_1.0.0_all.ipk","subscribe":true}'

#!/bin/bash
# Opens both apps on an emulator, with and without internet, and fails when one of them crashes.
mkdir -p shots; U=com.bwpexperts.botportal; A=$U.admin; M=$U.MainActivity
shot(){ adb exec-out screencap -p > shots/$1.png; }
adb logcat -c; adb install -r out/BotPortal.apk; adb install -r out/BotControl-admin.apk
adb shell am start -W -n $U/$M; sleep 1; shot 1-user-start; sleep 15; shot 2-user-login
adb shell input tap 540 1000; sleep 3; shot 3-user-tap; adb shell input keyevent 4; sleep 2
adb shell am start -W -n $A/$M; sleep 12; shot 4-admin
adb shell svc wifi disable; adb shell svc data disable; sleep 4
adb shell am force-stop $U; adb shell am start -n $U/$M; sleep 6; shot 5-offline
adb shell svc wifi enable; adb shell svc data enable; sleep 12
adb shell input keyevent 61; adb shell input keyevent 66; sleep 10; shot 6-online-again
adb shell input keyevent 3; sleep 2; adb shell input swipe 540 1900 540 500; sleep 3; shot 7-icons
adb logcat -d > shots/log.txt
if grep -A3 'FATAL EXCEPTION' shots/log.txt | grep -q "$U"; then grep -A25 'FATAL EXCEPTION' shots/log.txt; exit 1; fi
echo "No crash"

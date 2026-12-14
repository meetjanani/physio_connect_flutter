#!/usr/bin/env bash
# Pays the Razorpay TEST-mode checkout during
# integration_test/patient_doctor_e2e_test.dart, which cannot touch the native
# checkout screen itself.
#
# Usage (in a second terminal, while the test runs):
#   scripts/e2e_razorpay_driver.sh <device-id> <flutter-test-log>
#
# It waits for the test to print "E2E-PAY-KEY: TEST" (never acts on LIVE),
# then taps "Apps & UPI" in the checkout, which Razorpay test mode accepts.
# Tap coordinates are for a 1440x3120 screen (Samsung S948B); adjust for
# other devices.
set -euo pipefail
DEVICE="${1:?device id}"
LOG="${2:?flutter test log file}"

until grep -q "E2E-PAY-KEY:" "$LOG" 2>/dev/null; do sleep 1; done
if ! grep -q "E2E-PAY-KEY: TEST" "$LOG"; then
  echo "Razorpay key is not a test key; not paying." >&2
  exit 1
fi

until adb -s "$DEVICE" shell dumpsys activity activities \
  | grep -q "topResumedActivity=.*com.razorpay.CheckoutActivity"; do
  sleep 1
done
sleep 4 # let the checkout WebView render
adb -s "$DEVICE" shell input tap 405 1762 # "Apps & UPI ..."
echo "Tapped Razorpay test checkout."

#!/usr/bin/env python3
"""
SATSET Test Suite: Security & Least Privilege Permission Audit
"""
import sys
import re
import os
import zipfile

BASE_DIR = os.path.join(os.path.dirname(__file__), "..")

def check_content_permissions(label, content):
    errors = []

    # 1. Private key must NOT be chmod 644 or 777
    if re.search(r"chmod\s+644\s+.*xray\.key", content):
        errors.append(f"{label}: xray.key is set to world-readable mode 644 (Insecure)")
    if re.search(r"chmod\s+777\s+.*xray\.key", content):
        errors.append(f"{label}: xray.key is set to world-writable mode 777 (Critical Vulnerability)")

    # 2. Private key should be chmod 640
    if not re.search(r"chmod\s+640\s+.*xray\.key", content):
        errors.append(f"{label}: xray.key missing least-privilege mode 640")

    # 3. Private key group should be www-data
    if not re.search(r"chown\s+root:www-data\s+.*xray\.key", content):
        errors.append(f"{label}: xray.key missing group ownership root:www-data")

    # 4. /etc/xray must NOT be chown -R www-data:www-data /etc/xray
    if re.search(r"chown\s+-R\s+www-data:www-data\s+/etc/xray\b", content):
        errors.append(f"{label}: /etc/xray is recursively owned by www-data (Vulnerability: web workers could overwrite system configs)")

    return errors

def check_file_permissions(filepath):
    with open(filepath, "r", encoding="utf-8") as f:
        return check_content_permissions(filepath, f.read())

def main():
    print("=== [5/7] Testing Security & Least Privilege Permissions ===")
    targets = [
        os.path.join(BASE_DIR, "setup.sh"),
        os.path.join(BASE_DIR, "update.sh"),
    ]

    all_errors = []
    for target in targets:
        if os.path.isfile(target):
            with open(target, "r", encoding="utf-8") as f:
                tcontent = f.read()
            errs = check_content_permissions(target, tcontent)
            if "--only-upgrade" in tcontent and "nginx" in tcontent:
                errs.append(f"{target}: uses '--only-upgrade' for nginx (skips fresh install with exit 0)")
            if errs:
                all_errors.extend(errs)
            else:
                print(f"  [PASS] {os.path.basename(target)} adheres strictly to least-privilege permissions")

    menu_zip_path = os.path.join(BASE_DIR, "menu", "menu.zip")
    if os.path.isfile(menu_zip_path):
        with zipfile.ZipFile(menu_zip_path, "r") as z:
            for item in ["menu/fix-nginx", "menu/addhost", "menu/fixcert"]:
                content = z.read(item).decode("utf-8", errors="ignore")
                errs = check_content_permissions(f"menu.zip:{item}", content)
                if "acme-install.netlify.app" in content:
                    errs.append(f"menu.zip:{item}: contains dead URL acme-install.netlify.app")
                if "--only-upgrade" in content and "nginx" in content:
                    errs.append(f"menu.zip:{item}: uses '--only-upgrade' for nginx (skips fresh install with exit 0)")
                if errs:
                    all_errors.extend(errs)
                else:
                    print(f"  [PASS] {item} in menu.zip adheres strictly to least-privilege permissions")

            menu_main = z.read("menu/menu").decode("utf-8", errors="ignore")
            if re.search(r"grep\s+-c.*\|\|\s*echo\s+", menu_main):
                all_errors.append("menu.zip:menu/menu: contains 'grep -c ... || echo 0' double-zero bug")
            else:
                print("  [PASS] menu/menu count parsing free from grep -c double-zero bug")

            autoreboot_content = z.read("menu/autoreboot").decode("utf-8", errors="ignore")
            if "/etc/cron.d/daily_reboot" not in autoreboot_content:
                all_errors.append("menu.zip:menu/autoreboot: does not clean up /etc/cron.d/daily_reboot")
            else:
                print("  [PASS] menu/autoreboot in menu.zip properly manages /etc/cron.d/daily_reboot")

    if all_errors:
        print("\nSecurity Audit Violations Found:")
        for err in all_errors:
            print(f"  [FAIL] {err}")
        sys.exit(1)
    else:
        print("\nSummary: All security permission checks PASSED.")

if __name__ == "__main__":
    main()

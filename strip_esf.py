import os

pbxproj_path = 'KeyGuard.xcodeproj/project.pbxproj'
with open(pbxproj_path, 'r') as f:
    lines = f.readlines()

new_lines = []
for line in lines:
    if 'EndpointSecurity.framework' not in line:
        new_lines.append(line)

with open(pbxproj_path, 'w') as f:
    f.writelines(new_lines)

print("Stripped EndpointSecurity.framework from pbxproj")

import sys
from pbxproj import XcodeProject

project = XcodeProject.load('KeyGuard.xcodeproj/project.pbxproj')

for target in project.objects.get_targets():
    if target.name == 'KeyGuard':
        project.set_flags('CODE_SIGN_ENTITLEMENTS', 'KeyGuard.entitlements', target_name=target.name)
    elif target.name == 'com.keyguard.agent':
        project.set_flags('CODE_SIGN_ENTITLEMENTS', 'Agent.entitlements', target_name=target.name)

project.save()
print("Successfully set CODE_SIGN_ENTITLEMENTS.")

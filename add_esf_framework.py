import sys
from pbxproj import XcodeProject

project = XcodeProject.load('KeyGuard.xcodeproj/project.pbxproj')
project.add_file('System/Library/Frameworks/EndpointSecurity.framework', tree='SDKROOT', target_name='com.keyguard.agent')
project.save()
print("Added EndpointSecurity.framework to com.keyguard.agent")

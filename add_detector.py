import sys
from pbxproj import XcodeProject

project = XcodeProject.load('KeyGuard.xcodeproj/project.pbxproj')
project.add_file('com.keyguard.agent/Agent/KeyloggerDetector.swift', force=False, target_name='com.keyguard.agent')
project.save()
print("Added KeyloggerDetector.swift to target.")

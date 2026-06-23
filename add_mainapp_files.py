import sys
from pbxproj import XcodeProject

project = XcodeProject.load('KeyGuard.xcodeproj/project.pbxproj')
project.add_file('KeyGuard/MainApp/BiometricEngine.swift', force=False, target_name='KeyGuard')
project.add_file('KeyGuard/MainApp/TrustScoreManager.swift', force=False, target_name='KeyGuard')
project.save()
print("Added files to MainApp target.")

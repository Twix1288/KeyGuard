import sys
from pbxproj import XcodeProject

project = XcodeProject.load('KeyGuard.xcodeproj/project.pbxproj')
project.add_file('KeyGuard/MainApp/MainView.swift', force=False, target_name='KeyGuard')
project.add_file('KeyGuard/MainApp/SecureEnclaveManager.swift', force=False, target_name='KeyGuard')

project.save()
print("Successfully added files to project.")

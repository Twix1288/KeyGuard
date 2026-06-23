import sys
from pbxproj import XcodeProject

project = XcodeProject.load('KeyGuard.xcodeproj/project.pbxproj')
project.remove_files_by_path('KeyGuard/MainApp/main.swift')
project.add_file('KeyGuard/MainApp/KeyGuardApp.swift', force=False, target_name='KeyGuard')

project.save()
print("Successfully updated project files.")

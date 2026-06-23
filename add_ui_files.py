import sys
from pbxproj import XcodeProject

project = XcodeProject.load('KeyGuard.xcodeproj/project.pbxproj')
files_to_add = [
    'KeyGuard/MainApp/EnrollmentView.swift',
    'KeyGuard/MainApp/LockoutOverlayView.swift',
    'KeyGuard/MainApp/KeyboardMap.swift',
    'KeyGuard/MainApp/SupabaseLogger.swift'
]

for file in files_to_add:
    project.add_file(file, force=False, target_name='KeyGuard')

project.save()
print("Added files to MainApp target.")

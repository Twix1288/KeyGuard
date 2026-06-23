from pbxproj import XcodeProject

project = XcodeProject.load('KeyGuard.xcodeproj/project.pbxproj')

for target in project.objects.get_targets():
    print(f"Checking target: {target.name}")
    for phase_id in target.buildPhases:
        phase = project.objects[phase_id]
        if phase.isa in ['PBXSourcesBuildPhase', 'PBXResourcesBuildPhase', 'PBXHeadersBuildPhase', 'PBXFrameworksBuildPhase']:
            seen = set()
            deduped_files = []
            for file_id in phase.files:
                build_file = project.objects[file_id]
                # Identify duplicate by the underlying fileRef to ensure we don't have multiple PBXBuildFiles pointing to the same PBXFileReference
                file_ref = build_file.fileRef
                if file_ref not in seen:
                    seen.add(file_ref)
                    deduped_files.append(file_id)
                else:
                    print(f"Removing duplicate build file for fileRef {file_ref} from phase {phase.isa} in target {target.name}")
                    # Delete the duplicate PBXBuildFile object from the project
                    del project.objects[file_id]
            phase.files = deduped_files

project.save()
print("Deduplicated target build files successfully.")

require 'xcodeproj'
project = Xcodeproj::Project.open('KeyGuard.xcodeproj')

# Fix Main App Target
main_target = project.targets.find { |t| t.name == 'KeyGuard' }
main_group = project.main_group.find_subpath(File.join('KeyGuard', 'MainApp'), false)
if main_group && main_target
  main_group.files.each do |file_ref|
    if file_ref.path.end_with?('.swift') && !main_target.source_build_phase.files_references.include?(file_ref)
      puts "Adding #{file_ref.path} to #{main_target.name}"
      main_target.source_build_phase.add_file_reference(file_ref)
    end
  end
end

# Fix Agent Target (Add missing DualLayerEngine)
agent_target = project.targets.find { |t| t.name == 'com.keyboardbio.agent' || t.name == 'com.keyguard.agent' || t.name == 'Agent' || t.name == 'com.keyboardbio.agent' }
agent_group = project.main_group.find_subpath('Agent', false)
if agent_group && agent_target
  Dir.glob('com.keyguard.agent/Agent/*.swift').each do |file_path|
    file_name = File.basename(file_path)
    # Check if it exists in group
    file_ref = agent_group.files.find { |f| f.path == file_name || f.path == file_path || f.name == file_name }
    if file_ref.nil?
      puts "Re-adding missing reference for #{file_name}"
      file_ref = agent_group.new_file(file_path)
    end
    
    if !agent_target.source_build_phase.files_references.include?(file_ref)
      puts "Adding #{file_name} to #{agent_target.name}"
      agent_target.source_build_phase.add_file_reference(file_ref)
    end
  end
end

project.save
puts "Fixed Xcode project!"

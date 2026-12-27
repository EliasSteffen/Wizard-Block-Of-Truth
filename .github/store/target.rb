require 'xcodeproj'
p = Xcodeproj::Project.open('Wizard-Block-Of-Truth.xcodeproj')
app = p.targets.find { |t| t.product_type == 'com.apple.product-type.application' }
t = p.new_target(:ui_test_bundle, 'StoreTests', :ios, '18.0')
t.add_file_references([p.new_file(File.expand_path('.github/store/StoreTests.swift'))])
t.add_dependency(app)
t.build_configurations.each do |c|
  c.build_settings.merge!('TEST_TARGET_NAME' => app.name, 'PRODUCT_BUNDLE_IDENTIFIER' => 'test.store', 'GENERATE_INFOPLIST_FILE' => 'YES',
    'SWIFT_VERSION' => '6.0', 'PRODUCT_NAME' => 'StoreTests', 'CODE_SIGNING_ALLOWED' => 'NO')
end
p.save
s = Xcodeproj::XCScheme.new
s.add_build_target(app); s.add_test_target(t); s.set_launch_target(app)
s.save_as(p.path, 'StoreTests', true)

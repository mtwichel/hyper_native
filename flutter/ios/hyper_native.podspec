# For apps that still use CocoaPods.
Pod::Spec.new do |s|
  s.name = 'hyper_native'
  s.version = '0.1.0'
  s.summary = 'Opens a page for signing in, for the Flutter client of hyper_native.'
  s.homepage = 'https://github.com/mtwichel/hyper_native'
  s.license = { :type => 'MIT', :file => '../LICENSE' }
  s.author = 'hyper_native'
  s.source = { :path => '.' }
  s.source_files = 'hyper_native/Sources/hyper_native/**/*.swift'
  s.dependency 'Flutter'
  s.platform = :ios, '13.0'
  s.swift_version = '5.0'
end

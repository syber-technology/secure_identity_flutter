Pod::Spec.new do |s|
  s.name             = 'secure_identity_flutter'
  s.version          = '1.1.0'
  s.summary          = 'Native Flutter identity verification SDK using Apple Vision on iOS 13+.'
  s.description      = <<-DESC
Native Flutter identity verification SDK using Apple built-in Vision.framework on iOS 13.0+ with zero third-party CocoaPods.
                       DESC
  s.homepage         = 'https://veyra.sybertechnology.com'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'VEYRA' => 'support@sybertechnology.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'
  s.frameworks       = 'Vision', 'CoreImage', 'CoreGraphics', 'UIKit'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version    = '5.0'
end

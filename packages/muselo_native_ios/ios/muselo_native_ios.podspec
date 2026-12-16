Pod::Spec.new do |s|
  s.name             = 'muselo_native_ios'
  s.version          = '1.0.0'
  s.summary          = 'iOS native modules of muselo.'
  s.homepage         = 'https://github.com/lyswhut/lx-music-mobile'
  s.license          = { :type => 'Apache-2.0' }
  s.author           = { 'muselo' => 'none' }
  s.source           = { :path => '.' }
  s.source_files     = 'muselo_native_ios/Sources/muselo_native_ios/**/*.swift'
  s.dependency 'Flutter'
  s.platform = :ios, '13.0'
  s.swift_version = '5.0'
end

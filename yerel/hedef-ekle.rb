# Kumandam'a özel yerel kodu `npx cap add ios`'un ürettiği Xcode projesine ekler.
# kurulum.sh çağırır (bundle exec ruby yerel/hedef-ekle.rb). Tekrar çalıştırmak güvenlidir.
#
#   App hedefi ← yerel/App/*.swift (TVSoket eklentisi + MainViewController)
require 'fileutils'
require 'xcodeproj'

KOK = File.expand_path('..', __dir__)
IOS = File.join(KOK, 'ios', 'App')
YEREL = File.join(KOK, 'yerel')

app_klasor = File.join(IOS, 'App')
Dir[File.join(YEREL, 'App', '*.swift')].each { |f| FileUtils.cp(f, app_klasor) }

proje = Xcodeproj::Project.open(File.join(IOS, 'App.xcodeproj'))
app = proje.targets.find { |t| t.name == 'App' } or abort('App hedefi bulunamadı')
app_grup = proje.main_group.children.find { |c| c.isa == 'PBXGroup' && (c.path == 'App' || c.name == 'App') } or abort('App grubu bulunamadı')

Dir[File.join(YEREL, 'App', '*.swift')].each do |f|
  ad = File.basename(f)
  ref = app_grup.files.find { |x| x.path == ad } || app_grup.new_reference(ad)
  app.source_build_phase.add_file_reference(ref) unless app.source_build_phase.files_references.include?(ref)
end

proje.save
puts "    App: #{app.source_build_phase.files_references.map(&:path).compact.sort.join(', ')}"

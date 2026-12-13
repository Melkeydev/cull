# Homebrew formula for Cull, served from this repository:
#
#   brew tap melkeydev/cull https://github.com/Melkeydev/cull
#   brew trust melkeydev/cull
#   brew install cull
#
# It installs the released build, so nothing is compiled. `brew install --HEAD cull` builds the
# main branch from source instead, which needs Swift 6.
class Cull < Formula
  desc "Find the Mac apps you stopped using and remove them with their leftovers"
  homepage "https://github.com/Melkeydev/cull"
  url "https://github.com/Melkeydev/cull/releases/download/v0.1.0/Cull.zip"
  version "0.1.0"
  sha256 "b9b3bdd57a9354fb22cb36bf341acfee835d68dcf1ab6000a4c2f7b94e1d98ef"
  license "MIT"
  head "https://github.com/Melkeydev/cull.git", branch: "main"

  depends_on macos: :sonoma

  def install
    if build.head?
      # Homebrew already sandboxes the build, and SwiftPM cannot nest its own inside it.
      ENV["CULL_BUILD_FLAGS"] = "--disable-sandbox"
      system "./scripts/bundle.sh"
      prefix.install "build/Cull.app"
    elsif File.directory?("Cull.app")
      prefix.install "Cull.app"
    else
      # The zip holds Cull.app alone, so Homebrew has already stepped inside it.
      (prefix/"Cull.app").install "Contents"
    end

    (bin/"cull").write <<~SH
      #!/bin/bash
      # With no arguments this opens Cull's window; with arguments it runs a command (cull --list).
      if [ $# -eq 0 ]; then exec open "#{opt_prefix}/Cull.app"; fi
      exec "#{opt_prefix}/Cull.app/Contents/MacOS/Cull" "$@"
    SH
    chmod 0755, bin/"cull"
  end

  def caveats
    <<~EOS
      Open Cull with:
        cull
      To have it in Launchpad and Spotlight too:
        ln -sf #{opt_prefix}/Cull.app /Applications/Cull.app
    EOS
  end

  test do
    system bin/"cull", "--list"
  end
end

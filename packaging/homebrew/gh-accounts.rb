# typed: false
# frozen_string_literal: true

# Homebrew formula for gh-accounts v1.1.0.
# The Unix tarball extracts to gh-accounts-1.1.0/; Homebrew strips that prefix.
class GhAccounts < Formula
  desc "Manage multiple GitHub SSH identities"
  homepage "https://github.com/noejunior299/gh-accounts"
  url "https://github.com/noejunior299/gh-accounts/releases/download/v1.1.0/gh-accounts-1.1.0-unix.tar.gz"
  sha256 "ecf53f3c9b3fe578b737c40fede7dec854c29c317242c83de26b50785290c418"
  license "MIT"

  depends_on "bash"

  def install
    # Keep bin/ and lib/ siblings so the CLI can resolve ../lib after the
    # prefix/bin symlink is followed with readlink.
    (libexec/"bin").install "bin/gh-accounts"
    (libexec/"lib").install Dir["lib/*.sh"]
    libexec.install "VERSION", "LICENSE"
    bin.install_symlink libexec/"bin/gh-accounts"

    (share/"gh-accounts").install "lib", "VERSION", "LICENSE", "completions", "man"

    bash_completion.install "completions/gh-accounts.bash" => "gh-accounts"
    fish_completion.install "completions/gh-accounts.fish"
    # v1.0.0 archives ship bash and fish completions. Later tarballs also
    # include completions/_gh-accounts.
    zsh_completion.install "completions/_gh-accounts" if File.exist?("completions/_gh-accounts")
    man1.install "man/gh-accounts.1"
  end

  test do
    assert_match "gh-accounts v#{version}", shell_output("#{bin}/gh-accounts version")
  end
end

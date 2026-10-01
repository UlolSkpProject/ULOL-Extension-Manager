# frozen_string_literal: true
# encoding: UTF-8

require 'fileutils'
require 'zlib'

module ULOL
  module ExtensionManager
    # Small, dependency-free ZIP reader for RBZ packages. SketchUp ships zlib,
    # but RubyZip is not part of the public SketchUp Ruby runtime.
    module ZipArchive
      module_function

      set_constant = lambda do |name, value|
        remove_const(name) if const_defined?(name, false)
        const_set(name, value)
      end

      set_constant.call(:EOCD_SIGNATURE, "PK\x05\x06".b.freeze)
      set_constant.call(:CENTRAL_SIGNATURE, "PK\x01\x02".b.freeze)
      set_constant.call(:LOCAL_SIGNATURE, "PK\x03\x04".b.freeze)
      set_constant.call(:MAX_ENTRIES, 10_000)
      set_constant.call(:MAX_FILE_SIZE, 256 * 1024 * 1024)
      set_constant.call(:MAX_TOTAL_SIZE, 512 * 1024 * 1024)
      set_constant.call(
        :Entry,
        Struct.new(
          :name,
          :flags,
          :method,
          :crc32,
          :compressed_size,
          :uncompressed_size,
          :external_attributes,
          :local_offset,
          keyword_init: true
        )
      )

      def extract(archive_path, destination)
        FileUtils.mkdir_p(destination)

        File.open(archive_path, 'rb') do |io|
          entries = read_entries(io)
          validate_entries(entries)
          entries.each { |entry| extract_entry(io, entry, destination) }
        end

        true
      end

      def read_entries(io)
        central_offset, entry_count = read_end_of_central_directory(io)
        raise "RBZ contains too many entries: #{entry_count}" if entry_count > MAX_ENTRIES

        io.seek(central_offset)

        Array.new(entry_count) do
          signature = io.read(4)
          raise 'Invalid RBZ central directory' unless signature == CENTRAL_SIGNATURE

          header = io.read(42)
          raise 'Truncated RBZ central directory' unless header&.bytesize == 42

          fields = header.unpack('v6V3v5V2')
          flags = fields[2]
          method = fields[3]
          crc32 = fields[6]
          compressed_size = fields[7]
          uncompressed_size = fields[8]
          name_length = fields[9]
          extra_length = fields[10]
          comment_length = fields[11]
          disk_number = fields[12]
          external_attributes = fields[14]
          local_offset = fields[15]

          raise 'Multi-disk RBZ archives are not supported' unless disk_number.zero?
          raise 'ZIP64 RBZ archives are not supported' if [compressed_size, uncompressed_size, local_offset].include?(0xffffffff)

          raw_name = io.read(name_length)
          raise 'Truncated RBZ entry name' unless raw_name&.bytesize == name_length

          io.seek(extra_length + comment_length, IO::SEEK_CUR)

          Entry.new(
            name: decode_name(raw_name, flags),
            flags: flags,
            method: method,
            crc32: crc32,
            compressed_size: compressed_size,
            uncompressed_size: uncompressed_size,
            external_attributes: external_attributes,
            local_offset: local_offset
          )
        end
      end

      def read_end_of_central_directory(io)
        file_size = io.size
        search_size = [file_size, 65_557].min
        io.seek(file_size - search_size)
        tail = io.read(search_size)
        offset = tail.rindex(EOCD_SIGNATURE)
        raise 'Invalid RBZ: end of central directory not found' unless offset

        fields = tail.byteslice(offset + 4, 18)
        raise 'Truncated RBZ end of central directory' unless fields&.bytesize == 18

        disk_number, central_disk, disk_entries, total_entries,
          _central_size, central_offset, comment_length = fields.unpack('v4V2v')

        unless offset + 22 + comment_length == tail.bytesize
          raise 'Invalid RBZ end of central directory'
        end
        unless disk_number.zero? && central_disk.zero? && disk_entries == total_entries
          raise 'Multi-disk RBZ archives are not supported'
        end

        [central_offset, total_entries]
      end

      def validate_entries(entries)
        total_size = 0
        seen_paths = {}

        entries.each do |entry|
          safe_parts(entry.name)
          raise "Encrypted RBZ entry is not supported: #{entry.name}" unless (entry.flags & 0x1).zero?
          unless [0, 8].include?(entry.method)
            raise "Unsupported RBZ compression method #{entry.method}: #{entry.name}"
          end
          raise "RBZ entry is too large: #{entry.name}" if entry.uncompressed_size > MAX_FILE_SIZE
          raise "RBZ symlink entry is not allowed: #{entry.name}" if symlink?(entry)

          total_size += entry.uncompressed_size
          raise 'RBZ expands beyond the allowed size' if total_size > MAX_TOTAL_SIZE

          key = entry.name.tr('\\', '/').downcase.sub(%r{/+\z}, '')
          next if key.empty?
          raise "Duplicate RBZ path: #{entry.name}" if seen_paths[key]

          seen_paths[key] = true
        end
      end

      def extract_entry(io, entry, destination)
        parts = safe_parts(entry.name)
        return if parts.empty?

        target = File.join(destination, *parts)
        if directory?(entry)
          FileUtils.mkdir_p(target)
          return
        end

        io.seek(entry.local_offset)
        signature = io.read(4)
        raise "Invalid local RBZ header: #{entry.name}" unless signature == LOCAL_SIGNATURE

        header = io.read(26)
        raise "Truncated local RBZ header: #{entry.name}" unless header&.bytesize == 26

        local_fields = header.unpack('v5V3v2')
        name_length = local_fields[8]
        extra_length = local_fields[9]
        io.seek(name_length + extra_length, IO::SEEK_CUR)

        compressed = io.read(entry.compressed_size)
        unless compressed&.bytesize == entry.compressed_size
          raise "Truncated RBZ entry: #{entry.name}"
        end

        content = inflate(compressed, entry.method, entry.name)
        unless content.bytesize == entry.uncompressed_size
          raise "RBZ entry size mismatch: #{entry.name}"
        end
        unless Zlib.crc32(content) == entry.crc32
          raise "RBZ entry checksum mismatch: #{entry.name}"
        end

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite(target, content)
      end

      def inflate(data, method, name)
        return data if method.zero?

        inflater = Zlib::Inflate.new(-Zlib::MAX_WBITS)
        inflater.inflate(data) + inflater.finish
      rescue Zlib::Error => e
        raise "Unable to decompress RBZ entry #{name}: #{e.message}"
      ensure
        inflater&.close
      end

      def safe_parts(name)
        normalized = name.to_s.tr('\\', '/')
        raise 'RBZ entry contains a null byte' if normalized.include?("\0")
        raise "Absolute RBZ path is not allowed: #{name}" if normalized.start_with?('/')
        raise "Drive-qualified RBZ path is not allowed: #{name}" if normalized.match?(/\A[A-Za-z]:/)

        parts = normalized.split('/').reject(&:empty?)
        if parts.any? { |part| part == '.' || part == '..' }
          raise "Unsafe RBZ path: #{name}"
        end

        parts
      end

      def decode_name(raw_name, flags)
        source_encoding = (flags & 0x800).zero? ? Encoding.find('IBM437') : Encoding::UTF_8
        raw_name.dup.force_encoding(source_encoding).encode(Encoding::UTF_8)
      rescue Encoding::InvalidByteSequenceError, Encoding::UndefinedConversionError
        raise 'RBZ contains an invalid entry name'
      end

      def directory?(entry)
        entry.name.end_with?('/', '\\')
      end

      def symlink?(entry)
        unix_mode = (entry.external_attributes >> 16) & 0xffff
        (unix_mode & 0xf000) == 0xa000
      end
    end
  end
end

function [streams, fileInfo] = readXdfMini(filename)
%READXDFMINI Minimal XDF reader for LSL streams (test helper).
%>
%> Parses the subset of the XDF format written by LabRecorder and returns
%> per-stream metadata, samples and timestamps. Supports numeric channel
%> formats and `string` (cf_string) streams.
%>
%> @param filename path to an .xdf file
%> @return streams struct array with fields name, type, channelCount,
%>   channelFormat, sampleRate, sourceId, xml, timeSeries, timestamps.
%>   timeSeries is #channels x #samples numeric for numeric formats, and a
%>   #channels x #samples cell array of char for `string` streams.
%> @return fileInfo struct with the file header XML in .xml
%>
%> @note Used only to verify XDF output from a live LabRecorder in tests.

	fid = fopen(filename, 'r', 'ieee-le');
	if fid < 0
		error('readXdfMini:openFailed', 'Cannot open %s', filename);
	end
	cleaner = onCleanup(@() fclose(fid));

	magic = fread(fid, 4, '*char')';
	if ~strcmp(magic, 'XDF:')
		error('readXdfMini:badMagic', '%s is not an XDF file', filename);
	end

	streams = struct('name',{},'type',{},'channelCount',{}, ...
		'channelFormat',{},'sampleRate',{},'sourceId',{},'xml',{}, ...
		'timeSeries',{},'timestamps',{});
	fileInfo = struct('xml','');
	ids = [];
	chunks = {};
	tstamps = {};

	while true
		len = readVarLen(fid);
		if len == 0; break; end
		tag = fread(fid, 1, 'uint16');
		switch tag
			case 1 % FileHeader
				fileInfo.xml = char(fread(fid, len-2, '*char')');
			case 2 % StreamHeader
				sid = fread(fid, 1, 'uint32');
				xml = char(fread(fid, len-6, '*char')');
				idx = numel(streams) + 1;
				ids(idx) = sid; %#ok<AGROW>
				streams(idx).name = xmlTag(xml, 'name');
				streams(idx).type = xmlTag(xml, 'type');
				streams(idx).channelCount = str2double(xmlTag(xml, 'channel_count'));
				streams(idx).channelFormat = xmlTag(xml, 'channel_format');
				streams(idx).sampleRate = str2double(xmlTag(xml, 'nominal_srate'));
				streams(idx).sourceId = xmlTag(xml, 'source_id');
				streams(idx).xml = xml;
				if strcmp(streams(idx).channelFormat, 'string')
					streams(idx).timeSeries = cell(streams(idx).channelCount, 0);
				else
					streams(idx).timeSeries = zeros(streams(idx).channelCount, 0);
				end
				streams(idx).timestamps = zeros(1, 0);
				chunks{idx} = {}; %#ok<AGROW>
				tstamps{idx} = {}; %#ok<AGROW>
			case 3 % Samples
				sid = fread(fid, 1, 'uint32');
				idx = find(ids == sid, 1);
				if isempty(idx)
					error('readXdfMini:unknownStream', ...
						'Sample chunk for unknown stream id %d', sid);
				end
				nch = streams(idx).channelCount;
				fmt = streams(idx).channelFormat;
				ns = readVarLen(fid);
				isStr = strcmp(fmt, 'string');
				if ~isStr
					readfmt = formatToFread(fmt);
					vals = zeros(nch, ns);
				else
					vals = cell(nch, ns);
				end
				ts = zeros(1, ns);
				lastT = 0;
				if idx <= numel(tstamps) && ~isempty(tstamps{idx})
					lastT = tstamps{idx}{end}(end);
				end
				if streams(idx).sampleRate > 0
					interval = 1 / streams(idx).sampleRate;
				else
					interval = 0;
				end
				for s = 1:ns
					flag = fread(fid, 1, '*uint8');
					if ~isempty(flag) && flag ~= 0
						ts(s) = fread(fid, 1, '*double');
					else
						ts(s) = lastT + interval;
					end
					if isStr
						for ch = 1:nch
							slen = readVarLen(fid);
							if slen > 0
								vals{ch,s} = char(fread(fid, slen, '*uint8')');
							else
								vals{ch,s} = '';
							end
						end
					else
						vals(:,s) = fread(fid, nch, readfmt);
					end
					lastT = ts(s);
				end
				chunks{idx}{end+1} = vals; %#ok<AGROW>
				tstamps{idx}{end+1} = ts; %#ok<AGROW>
			case 4 % ClockOffset
				fread(fid, 1, 'uint32'); % stream id
				fread(fid, 2, '*double'); % collection time, offset
			case 6 % StreamFooter
				fread(fid, 1, 'uint32');
				fread(fid, len-6, '*uint8');
			otherwise
				fread(fid, len-2, '*uint8');
		end
	end

	for k = 1:numel(streams)
		if ~isempty(chunks{k})
			streams(k).timeSeries = [chunks{k}{:}];
			streams(k).timestamps = [tstamps{k}{:}];
		end
	end
end

% ========================================================================
function num = readVarLen(fid)
%> Read an XDF variable-length integer: 1, 4 or 8 bytes.
	first = fread(fid, 1, '*uint8');
	if isempty(first)
		num = 0;
		return
	end
	switch first
		case 1
			num = double(fread(fid, 1, '*uint8'));
		case 4
			num = double(fread(fid, 1, '*uint32'));
		case 8
			num = double(fread(fid, 1, '*uint64'));
		otherwise
			error('readXdfMini:badVarLen', ...
				'Invalid XDF variable-length integer prefix %d', first);
	end
end

% ========================================================================
function s = xmlTag(xml, tag)
%> First text value of a top-level stream header tag.
	tok = regexp(xml, ['<' tag '>([^<]*)</' tag '>'], 'tokens', 'once');
	if isempty(tok)
		s = '';
	else
		s = tok{1};
	end
end

% ========================================================================
function f = formatToFread(fmt)
	switch fmt
		case 'float32'
			f = '*float32';
		case 'double64'
			f = '*double';
		case 'int32'
			f = '*int32';
		case 'int16'
			f = '*int16';
		case 'int8'
			f = '*int8';
		case 'int64'
			f = '*int64';
		otherwise
			error('readXdfMini:unsupportedFormat', ...
				'Unsupported channel format "%s" in XDF reader', fmt);
	end
end

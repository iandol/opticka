function choice = menuN(mtitle, options, Opt)
%% menuN A modern rewrite of menuN using uifigure and uigridlayout
%
% Syntax:
%  choice = menuN(mtitle, options)
%  choice = menuN(mtitle, options, Opt)
%
% Input:
%  mtitle   - [string OR cell with 2 elements] - Menu window title and message
%           - {'Menu title','Menu Message'} - Supply different title and message
%           - {'Menu title',''} - Does not print any message
%           Note, the message has to be line breaked manually. This can be
%           achieved by inserting '|' where a line break should be done.
%  options  - [various] - Multifunctional:
%     (b) [cellstr]: Buttons are created with labels as in the cell array.
%     ex. options = {'option1', 'option2', ... }, results in:
%           |--mtitle---------|
%           |  [  option1  ]  |
%           |  [  option2  ]  |
%           |  [    ...    ]  |
%           |-----------------|
%     (r) [string && options(1:2) == 'r|' ]:
%           Radiobuttons for single selection, separate options with |:
%           Start an option string part with ¤ to have it default toggled on.
%     ex. options = 'r|option1|¤option2|...', results in:
%           |--mtitle--------|
%           |  O  option1    |
%           |  x  option2    |
%           |  O     ...     |
%           |  [OK][Cancel]  |
%           |----------------|
%     (p) [string && options(1:2) == 'p|' ]:
%           Popupmenu for single selection, separate options with |:
%           Start an option string part with ¤ to set it default toggled on.
%     ex. options = 'p|option1|option2|...', results in:
%           |--mtitle--------|
%           |  | optionX |v| |
%           |  [OK] [Cancel] |
%           |----------------|
%     (x) [string && options(1:2) == 'x|' ]:
%           Checkboxes with mutliselection, separate options with |:
%           Start an option string part with ¤ to set it default toggled on.
%     ex. options = 'x|option1|¤option2|...', results in:
%           |--mtitle--------|
%           | | | options    |
%           | |x| options    |
%           | | |    ...     |
%           | [OK][Cancel]   |
%           |----------------|
%     (l) [string && options(1:2) == 'l|']:
%           Listbox with mutliselection, separate options with |.
%           Start an option string part with ¤ to set it default toggled on.
%     ex. options = 'l|option1|option2|...', results in:
%           |--mtitle----------|
%           |  |  option1  |   |
%           |  |  option2  |   |
%           |  |    ...    |   |
%           |  [OK] [Cancel]   |
%           |------------------|
%     (s) [double, length == 2]: Slider is created from initial to final value.
%      or [double, length == 3]: Same slider but with third value as default
%     ex. options = [0,7,3.5], results in:
%           |--mtitle--------------|
%           | |<|====[]====|>| 3.5 |
%           | [  OK  ][  Cancel  ] |
%           |----------------------|
%     (t) [string && options(1:2) == 't|' ]:
%           Input text/edit box, returns string inputed into text box.
%           A single-line string becomes a one-line edit box; inserting a |
%           makes it a multiline text area.
%           Obvious numeric input (for which str2num is ok) is returned as
%           numerical values (ex, 14, 1:2:10, 0.35E+5).
%     ex. options = 't|my text|the second line', results in:
%           |--mtitle--------------|
%           | | my text          | |
%           | | the second line  | |
%           | [  OK  ][  Cancel  ] |
%           |----------------------|
%     (*) [cell-Nx2]: Multiple "choice groups" in the same menu:
%           Each cell element should have any of the syntaxes as above.
%           A gui menu window is then created with all of these selections of
%           choices. The second column of the cell should contain a subtitle for
%           the corresponding choice group. If the second input is empty no
%           subtitle is printed. The pushbutton type menu group (b) is changed
%           to a popupmenu selection (p) instead of pushbuttons. Example:
%     ex. options = {'p|option1|option2|...','subititle1';...
%                    'options2 part1|options2 part2','subtitle2';...
%                    [0,7,3.5],'subtitle3'}, results in:
%           |--mtitle---------------|
%           |  subtitle1            |
%           |  | options1     |v|   |        % Popupmenu (instead of buttons)
%           |  subtitle2            |
%           |  | options2 part1 |   |        % Listbox
%           |  | options2 part2 |   |        % Listbox
%           |  subtitle3            |
%           |  |<|===[]===|>| 3.5   |        % Slider
%           |  [  OK  ][  Cancel  ] |
%           |-----------------------|
%  Opt    - [struct]  - Structure containing options for font name, size etc.
%
% Layout:
%  The menu is normally laid out in a single column. If that would make the
%  window taller than the screen (for example several text boxes), the option
%  groups are split into two balanced columns and any listboxes or text areas
%  are shortened, so the window always fits on screen.
%
% Output:
%  choice - [double OR cell IF multiple options] - selected option(s)
%     (a) If multiple selection groups are used as by input of type (*) choice
%         is a cell array equal with length == number of rows in options.
%     (b) If an selection type allows multiselection the choice array
%         contains all selected options, (array instead of scalar).
%     (c) If any option group has no values selected its value is NaN.
%
% See also menuN, menu, inputdlg, uifigure, uigridlayout

%   Created by: Johan Winges (original menuN)
%   Rewritten: 2026-06-25 using uifigure + uigridlayout

	%% 1. Font and HiDPI detection
	lf = listfonts;
	if ismac
		SansFont = 'Avenir Next';
	elseif ispc
		SansFont = 'Calibri';
	else
		SansFont = 'Ubuntu';
	end
	if any(matches(lf, 'Source Sans 3'))
		SansFont = 'Source Sans 3';
	end

	fontSize = 13;
	buttonFontSize = 15;

	%% 2. Default Opt struct
	defOpt = struct();
	defOpt.fontName               = SansFont;
	defOpt.subtitleFontSize       = buttonFontSize;
	defOpt.pushbuttonFontSize     = fontSize;
	defOpt.popupmenuFontSize      = fontSize;
	defOpt.radiobuttonFontSize    = fontSize;
	defOpt.checkboxFontSize       = fontSize;
	defOpt.listboxFontSize        = fontSize;
	defOpt.sliderFontSize         = fontSize;
	defOpt.sliderStepsFraction    = [0.01, 0.1];
	defOpt.okButtonLabel          = 'OK';
	defOpt.pixelHeigthUIcontrol   = 30;
	defOpt.pixelPaddingHeigth     = [5, 5];
	defOpt.pixelPaddingWidth      = [6, 4];
	defOpt.InsteadOfPushUse       = 'p';
	defOpt.cancelButton           = true;
	defOpt.cancelButtonLabel      = 'Cancel';
	defOpt.standardCancelOutput   = NaN;
	defOpt.printTitleAsText       = true;
	defOpt.rowSpacingPx           = 6;
	defOpt.figureWidth            = 500;
	defOpt.figureEdgeMargin       = [60, 100]; %> [width, height] screen margin
	defOpt.maxFigureHeightFraction = 0.92;
	defOpt.maxFigureHeight        = []; %> explicit cap in uifigure units
	defOpt.twoColumnMinimumWidth  = 320;
	defOpt.columnGap              = 18;
	defOpt.textLineHeight         = 22;
	defOpt.listRowHeight          = 22;
	defOpt.sliderRowHeight        = 50; %> track plus the tick labels below it

	%% 3. Handle input arguments
	if nargin == 0
		mtitle = {'Opticka: menuNN', 'This is a menuN test dialog...'};
		options = {  [1,2,1.75], 'Loss parameter:';   ...
			'r|Test A|Test B|¤Default','Test procedure:';...
			'p|a|b|¤c','Select a, b or c:';...
			'x|Flux|¤E-Field|¤B-Field','Compute:';...
			't|First test|New user','Comment:';...
			't|1:2:12','Numeric edit:'};
		Opt = defOpt;
	elseif nargin == 3
		if isstruct(Opt)
			Opt = setdefaultsstruct(Opt, defOpt);
		else
			error('menuNN:input:Third input is not a structure.')
		end
	elseif nargin == 2
		Opt = defOpt;
	else
		error('menuNN:input:Insufficient inputs, menuNN need mtitle and options.')
	end

	%% 4. Parse mtitle
	if ~iscell(mtitle)
		if Opt.printTitleAsText
			mtitle = {mtitle, mtitle};
		else
			mtitle = {mtitle, ''};
		end
	end

	%% 5. Parse options and subtitles
	flagMakeOkButton = true;
	flagMakeOnlyCancelButton = false;

	if iscellstr(options) && isvector(options) && ...
			isempty(strfind(options{1}, '|')) %#ok<STREMP>
		options = {options};
		subtitles = {''};
		flagMakeOkButton = false;
		flagMakeOnlyCancelButton = true;
	elseif iscell(options) && size(options, 2) == 2
		Opt.usePopupInsteadOfPush = true;
		subtitles = options(:, 2);
		options = options(:, 1);
	else
		options = {options};
		subtitles = {''};
	end

	numOptionsGroups = length(options);

	%% 6. Pre-parse all option groups to determine types and row counts
	groupInfo = cell(numOptionsGroups, 1);
	for idx = 1:numOptionsGroups
		groupInfo{idx} = classifyOption(options{idx}, numOptionsGroups, Opt);
	end

	%% 7. Estimate row heights and plan the window layout
	hasTitleRow = ~isempty(mtitle{2});
	hasSubtitleRow = false(1, numOptionsGroups);
	subtitleHeights = zeros(1, numOptionsGroups);
	widgetHeights = zeros(1, numOptionsGroups);
	minWidgetHeights = zeros(1, numOptionsGroups);
	for idx = 1:numOptionsGroups
		if ~isempty(subtitles{idx})
			hasSubtitleRow(idx) = true;
			subtitleHeights(idx) = estimateLabelHeight(subtitles{idx}, ...
				Opt.subtitleFontSize);
		end
		widgetHeights(idx) = widgetRowHeight(groupInfo{idx}, Opt);
		minWidgetHeights(idx) = minimumWidgetHeight(groupInfo{idx}, Opt);
	end
	titleHeight = 0;
	if hasTitleRow
		titleHeight = estimateLabelHeight(mtitle{2}, Opt.subtitleFontSize);
	end
	buttonRowHeight = Opt.pixelHeigthUIcontrol;

	scr = get(0, 'ScreenSize');
	[uiScreenWidth, uiScreenHeight] = uiScreenSize(scr);
	if isempty(Opt.maxFigureHeight)
		maxFigureHeight = max(240, min(uiScreenHeight - ...
			Opt.figureEdgeMargin(2), ...
			round(uiScreenHeight * Opt.maxFigureHeightFraction)));
	else
		maxFigureHeight = max(240, Opt.maxFigureHeight);
	end
	%> two columns are only usable if a sensible column width remains
	twoColumnWidth = min(Opt.figureWidth, floor((uiScreenWidth - ...
		Opt.figureEdgeMargin(1) - Opt.columnGap) / 2));
	twoColumnsFitWidth = twoColumnWidth >= Opt.twoColumnMinimumWidth;

	plan = planMenuLayout(subtitleHeights, widgetHeights, ...
		minWidgetHeights, titleHeight, buttonRowHeight, ...
		maxFigureHeight, twoColumnsFitWidth, Opt);

	figWidth = Opt.figureWidth;
	if plan.useTwoColumns
		figWidth = 2 * twoColumnWidth + Opt.columnGap;
	end
	figHeight = plan.figHeight;

	%% 8. Create figure
	figX = max(1, round((uiScreenWidth - figWidth) / 2));
	figY = max(1, round((uiScreenHeight - figHeight) / 2));
	fig = uifigure( ...
		'Name', mtitle{1}, ...
		'WindowStyle', 'modal', ...
		'AutoResizeChildren', 'on', ...
		'Position', [figX, figY, figWidth, figHeight], ...
		'Scrollable', 'on', ...
		'Visible', 'on');

	%% 9. Create the layout grids
	if plan.useTwoColumns
		%> title, content and buttons span an outer two-column grid; the
		%> option groups are then stacked inside one grid per column
		mainGrid = uigridlayout(fig, [3, 2]);
		mainGrid.RowHeight = {'fit', 'fit', 'fit'};
		mainGrid.ColumnWidth = {'1x', '1x'};
		mainGrid.Padding = repmat(plan.padding, 1, 4);
		mainGrid.RowSpacing = 8;
		mainGrid.ColumnSpacing = Opt.columnGap;
		colGrids = cell(1, 2);
		for c = 1:2
			idx = find(plan.colOf == c);
			rowSpecs = cell(1, 0);
			for k = idx
				if hasSubtitleRow(k)
					rowSpecs{end+1} = subtitleHeights(k);
				end
				rowSpecs{end+1} = plan.widgetHeights(k);
			end
			colGrids{c} = uigridlayout(mainGrid, [numel(rowSpecs), 1]);
			colGrids{c}.RowHeight = rowSpecs;
			colGrids{c}.ColumnWidth = {'1x'};
			colGrids{c}.Padding = [0 0 0 0];
			colGrids{c}.RowSpacing = plan.rowSpacing;
			colGrids{c}.ColumnSpacing = 10;
			colGrids{c}.Layout.Row = 2;
			colGrids{c}.Layout.Column = c;
		end
	else
		rowSpecs = cell(1, 0);
		if hasTitleRow
			rowSpecs{end+1} = titleHeight;
		end
		for idx = 1:numOptionsGroups
			if hasSubtitleRow(idx)
				rowSpecs{end+1} = subtitleHeights(idx);
			end
			rowSpecs{end+1} = plan.widgetHeights(idx);
		end
		rowSpecs{end+1} = buttonRowHeight;
		mainGrid = uigridlayout(fig, [numel(rowSpecs), 1]);
		mainGrid.RowHeight = rowSpecs;
		mainGrid.ColumnWidth = {'1x'};
		mainGrid.Padding = repmat(plan.padding, 1, 4);
		mainGrid.RowSpacing = plan.rowSpacing;
		mainGrid.ColumnSpacing = 10;
	end

	colRow = ones(1, 2);

	%% 10. Title row
	if hasTitleRow
		titleLbl = addGridLabel(mainGrid, 1, mtitle{2}, Opt, ...
			Opt.subtitleFontSize, 'bold');
		if plan.useTwoColumns
			titleLbl.Layout.Column = [1, 2];
		else
			colRow(1) = 2;
		end
	end

	%% 11. Option group rows
	hOptions = cell(numOptionsGroups, 1);

	for idx = 1:numOptionsGroups
		if plan.useTwoColumns
			c = plan.colOf(idx);
			parentGrid = colGrids{c};
		else
			c = 1;
			parentGrid = mainGrid;
		end

		% Subtitle
		if hasSubtitleRow(idx)
			addGridLabel(parentGrid, colRow(c), subtitles{idx}, Opt, ...
				Opt.subtitleFontSize, 'bold');
			colRow(c) = colRow(c) + 1;
		end

		% Widget
		hOptions{idx} = addOptionGroup(parentGrid, colRow(c), ...
			groupInfo{idx}, fig, Opt);
		colRow(c) = colRow(c) + 1;
	end

	%% 12. Button row
	btnGrid = uigridlayout(mainGrid, [1, 2]);
	if plan.useTwoColumns
		btnGrid.Layout.Row = 3;
		btnGrid.Layout.Column = [1, 2];
	else
		btnGrid.Layout.Row = colRow(1);
		btnGrid.Layout.Column = 1;
	end
	btnGrid.RowHeight = {buttonRowHeight};
	btnGrid.Padding = [0 0 0 0];
	btnGrid.RowSpacing = 0;
	btnGrid.ColumnSpacing = 10;

	if flagMakeOkButton
		btnGrid.ColumnWidth = {'1x', '1x'};
		okBtn = uibutton(btnGrid, 'push', ...
			'Text', Opt.okButtonLabel, ...
			'FontName', Opt.fontName, ...
			'FontSize', Opt.pushbuttonFontSize, ...
			'ButtonPushedFcn', @(~,~) closeFig(fig, 'OK'));
		okBtn.Layout.Row = 1;
		okBtn.Layout.Column = 1;

		if Opt.cancelButton
			cancelBtn = uibutton(btnGrid, 'push', ...
				'Text', Opt.cancelButtonLabel, ...
				'FontName', Opt.fontName, ...
				'FontSize', Opt.pushbuttonFontSize, ...
				'ButtonPushedFcn', @(~,~) closeFig(fig, Opt.standardCancelOutput));
			cancelBtn.Layout.Row = 1;
			cancelBtn.Layout.Column = 2;
		end
	elseif flagMakeOnlyCancelButton && Opt.cancelButton
		btnGrid.ColumnWidth = {'1x'};
		cancelBtn = uibutton(btnGrid, 'push', ...
			'Text', Opt.cancelButtonLabel, ...
			'FontName', Opt.fontName, ...
			'FontSize', Opt.pushbuttonFontSize, ...
			'ButtonPushedFcn', @(~,~) closeFig(fig, Opt.standardCancelOutput));
		cancelBtn.Layout.Row = 1;
		cancelBtn.Layout.Column = 1;
	end

	%% 13. Show and wait
	fig.Visible = 'on';
	drawnow;
	uiwait(fig);

	%% 14. Collect results
	if ishandle(fig)
		choice = fig.UserData;
		if strcmp(choice, 'OK')
			choice = cell(numOptionsGroups, 1);
			for idx = 1:numOptionsGroups
				info = groupInfo{idx};
				hw = hOptions{idx};
				switch info.type
					case {'textarea', 'textedit'}
						tmpStr = char(hw.Value);
						[tmpVal, tmpStatus] = str2num(tmpStr); %#ok<ST2NM>
						if tmpStatus
							choice{idx} = tmpVal;
						else
							choice{idx} = tmpStr;
						end

					case 'popup'
						choice{idx} = find(strcmp(hw.Items, hw.Value), 1);

					case 'radio'
						selIdx = find(cellfun(@(r) r.Value, hw));
						if isempty(selIdx)
							choice{idx} = Opt.standardCancelOutput;
						else
							choice{idx} = selIdx;
						end

					case 'checkbox'
						selIdx = find(cellfun(@(c) c.Value, hw));
						choice{idx} = selIdx;

					case 'listbox'
						if isempty(hw.Value)
							choice{idx} = Opt.standardCancelOutput;
						else
							choice{idx} = find(ismember(hw.Items, hw.Value));
						end

					case 'slider'
						choice{idx} = hw{1}.Value;

					case 'pushbutton'
						choice{idx} = Opt.standardCancelOutput;
				end
			end
			if numOptionsGroups == 1
				choice = choice{1};
			end
		end
		delete(fig);
		disp('Bye...');
	else
		choice = Opt.standardCancelOutput;
	end
end

%% ========================================================================
%  Local helper functions
%  ========================================================================

function closeFig(fig, val)
% closeFig Store result and resume from uiwait
	fig.UserData = val;
	uiresume(fig);
end

function lbl = addGridLabel(parent, row, txt, Opt, fontSize, weight)
% addGridLabel Add a left-aligned label in a grid row
	lbl = uilabel(parent, ...
		'Text', strrep(txt, '|', newline), ...
		'FontName', Opt.fontName, ...
		'FontSize', fontSize, ...
		'FontWeight', weight, ...
		'HorizontalAlignment', 'left');
	lbl.Layout.Row = row;
	lbl.Layout.Column = 1;
end

function h = addOptionGroup(parent, row, info, fig, Opt)
% addOptionGroup Create the widget(s) for one option group in a grid row
	switch info.type

		case 'pushbutton'
			panel = uipanel(parent, 'BorderType', 'none');
			panel.Layout.Row = row;
			panel.Layout.Column = 1;
			numBtns = length(info.labels);
			innerGrid = uigridlayout(panel, [numBtns, 1]);
			innerGrid.RowHeight = repmat({'1x'}, 1, numBtns);
			innerGrid.ColumnWidth = {'1x'};
			innerGrid.RowSpacing = 4;
			innerGrid.Padding = [0 0 0 0];
			h = cell(numBtns, 1);
			for k = numBtns:-1:1
				h{k} = uibutton(innerGrid, 'push', ...
					'Text', info.labels{k}, ...
					'FontName', Opt.fontName, ...
					'FontSize', Opt.pushbuttonFontSize, ...
					'ButtonPushedFcn', @(~,~) closeFig(fig, k));
				h{k}.Layout.Row = k;
				h{k}.Layout.Column = 1;
			end

		case 'radio'
			%> A radio button could only be parented to a ButtonGroup
			%> until R2026b, which added figures, tabs, panels and grid
			%> layouts as parents (with uiselectiongroup for exclusivity).
			%> Parenting to a grid therefore fails on R2025b and older
			%> with "parent must be a buttongroup". Use a ButtonGroup on
			%> every release: it is the one parent that works everywhere
			%> and, unlike a bare grid, it keeps the buttons mutually
			%> exclusive without extra code.
			numRadios = length(info.labels);
			panel = uipanel(parent, 'BorderType', 'none');
			panel.Layout.Row = row;
			panel.Layout.Column = 1;
			panelGrid = uigridlayout(panel, [1, 1]);
			panelGrid.RowHeight = {'1x'};
			panelGrid.ColumnWidth = {'1x'};
			panelGrid.Padding = [0 0 0 0];
			btnGroup = uibuttongroup(panelGrid, ...
				'BorderType', 'none', 'Title', '');
			h = cell(numRadios, 1);
			for k = 1:numRadios
				h{k} = uiradiobutton(btnGroup, ...
					'Text', info.labels{k}, ...
					'FontName', Opt.fontName, ...
					'FontSize', Opt.radiobuttonFontSize);
			end
			%> a ButtonGroup never arranges its children, so stack them
			%> upwards from the bottom of the group (the row height set in
			%> step 7 guarantees there is room); SizeChangedFcn cannot help
			%> here because the figure uses AutoResizeChildren
			radioRowH = radioRowHeight(Opt);
			layoutRadios(btnGroup, h, radioRowH);
			if ~isempty(info.defaultIdx)
				h{info.defaultIdx(1)}.Value = true;
			end

		case 'popup'
			dropdown = uidropdown(parent, ...
				'Items', info.labels, ...
				'FontName', Opt.fontName, ...
				'FontSize', Opt.popupmenuFontSize);
			if ~isempty(info.defaultIdx)
				dropdown.Value = info.labels{info.defaultIdx(1)};
			else
				dropdown.Value = info.labels{1};
			end
			dropdown.Layout.Row = row;
			dropdown.Layout.Column = 1;
			h = dropdown;

		case 'checkbox'
			panel = uipanel(parent, 'BorderType', 'none');
			panel.Layout.Row = row;
			panel.Layout.Column = 1;
			numChecks = length(info.labels);
			innerGrid = uigridlayout(panel, [numChecks, 1]);
			innerGrid.RowHeight = repmat({'1x'}, 1, numChecks);
			innerGrid.ColumnWidth = {'1x'};
			innerGrid.RowSpacing = 2;
			innerGrid.Padding = [0 0 0 0];
			h = cell(numChecks, 1);
			for k = 1:numChecks
				h{k} = uicheckbox(innerGrid, ...
					'Text', info.labels{k}, ...
					'FontName', Opt.fontName, ...
					'FontSize', Opt.checkboxFontSize, ...
					'Value', ismember(k, info.defaultIdx));
				h{k}.Layout.Row = k;
				h{k}.Layout.Column = 1;
			end

		case 'listbox'
			listbox = uilistbox(parent, ...
				'Items', info.labels, ...
				'Multiselect', 'on', ...
				'FontName', Opt.fontName, ...
				'FontSize', Opt.listboxFontSize);
			if ~isempty(info.defaultIdx)
				listbox.Value = info.labels(info.defaultIdx);
			else
				listbox.Value = {};
			end
			listbox.Layout.Row = row;
			listbox.Layout.Column = 1;
			h = listbox;

		case 'slider'
			sliderGrid = uigridlayout(parent, [1, 2]);
			sliderGrid.ColumnWidth = {'1x', 'fit'};
			%> fill the row (not 'fit', which shrinks to the bare 3 px
			%> track and clips the tick labels drawn below it)
			sliderGrid.RowHeight = {'1x'};
			sliderGrid.RowSpacing = 0;
			sliderGrid.ColumnSpacing = 10;
			sliderGrid.Padding = [0 0 0 0];
			sliderGrid.Layout.Row = row;
			sliderGrid.Layout.Column = 1;

			numericVal = info.numericValue;
			sl = uislider(sliderGrid, ...
				'Limits', [numericVal(1), numericVal(2)], ...
				'Value', numericVal(3), ...
				'MajorTicks', linspace(numericVal(1), numericVal(2), 5));
			sl.Layout.Row = 1;
			sl.Layout.Column = 1;

			sliderLbl = uilabel(sliderGrid, ...
				'Text', num2str(numericVal(3)), ...
				'FontName', Opt.fontName, ...
				'FontSize', Opt.sliderFontSize, ...
				'HorizontalAlignment', 'center', ...
				'VerticalAlignment', 'center');
			sliderLbl.Layout.Row = 1;
			sliderLbl.Layout.Column = 2;

			sl.ValueChangedFcn = @(~,~) set(sliderLbl, 'Text', num2str(sl.Value));

			h = {sl, sliderLbl};

		case 'textarea'
			ta = uitextarea(parent, ...
				'Value', info.textValue, ...
				'FontName', Opt.fontName, ...
				'FontSize', Opt.popupmenuFontSize);
			ta.Layout.Row = row;
			ta.Layout.Column = 1;
			h = ta;

		case 'textedit'
			ef = uieditfield(parent, 'text', ...
				'Value', info.textValue, ...
				'FontName', Opt.fontName, ...
				'FontSize', Opt.popupmenuFontSize);
			ef.Layout.Row = row;
			ef.Layout.Column = 1;
			h = ef;
	end
end

function plan = planMenuLayout(subH, widH, minH, titleH, btnH, maxH, ...
		twoColumnsFitWidth, Opt)
% planMenuLayout Choose the number of columns and cap the window height
%> The dialog first tries a single column. If that is taller than the screen
%> it splits the option groups into two balanced columns; if it is still too
%> tall any text areas and listboxes are shortened, then row spacing and
%> padding are tightened. The returned figure height never exceeds maxH.
	plan = struct();
	plan.useTwoColumns = false;
	plan.colOf = ones(1, numel(widH));
	plan.widgetHeights = widH;
	plan.rowSpacing = Opt.rowSpacingPx;
	plan.padding = 10;
	plan.figHeight = 0;

	n = numel(widH);
	hSingle = menuContentHeight(subH, widH, titleH, btnH, plan.colOf, ...
		plan.rowSpacing, plan.padding);
	if hSingle <= maxH
		plan.figHeight = min(hSingle + 6, maxH);
		return
	end

	%> Too tall: try two balanced columns at the natural widget heights
	if n > 1 && twoColumnsFitWidth
		colOf = splitColumns(subH + widH);
		hTwo = menuContentHeight(subH, widH, titleH, btnH, colOf, ...
			plan.rowSpacing, plan.padding);
		if hTwo < hSingle
			plan.useTwoColumns = true;
			plan.colOf = colOf;
			hSingle = hTwo;
		end
	end

	%> Still too tall: take up the slack in the shorten-able rows
	for iter = 1:4
		if hSingle <= maxH
			break
		end
		slack = max(0, plan.widgetHeights - minH);
		if sum(slack) <= 0
			break
		end
		plan.widgetHeights = plan.widgetHeights - ...
			min(1, (hSingle - maxH) / sum(slack)) .* slack;
		hSingle = menuContentHeight(subH, plan.widgetHeights, titleH, ...
			btnH, plan.colOf, plan.rowSpacing, plan.padding);
	end

	%> Last resort: tighten the gaps before clipping anything
	if hSingle > maxH
		plan.rowSpacing = 2;
		plan.padding = 6;
		hSingle = menuContentHeight(subH, plan.widgetHeights, titleH, ...
			btnH, plan.colOf, plan.rowSpacing, plan.padding);
	end

	%> If the shortened single column now fits, prefer it over two columns
	if plan.useTwoColumns
		hOne = menuContentHeight(subH, plan.widgetHeights, titleH, btnH, ...
			ones(1, n), plan.rowSpacing, plan.padding);
		if hOne <= maxH && hOne <= hSingle
			plan.useTwoColumns = false;
			plan.colOf = ones(1, n);
			hSingle = hOne;
		end
	end

	plan.figHeight = min(hSingle + 6, maxH);
end

function [w, h] = uiScreenSize(scr)
% uiScreenSize Screen size expressed in the units uifigure positions use
%> On Linux MATLAB sizes uifigure windows using the display scale (driven by
%> the Xft.dpi resource) but reports the screen in physical pixels, so a
%> 150 dpi desktop makes every window 1.5625x larger than its Position says.
%> Dividing by the same factor lets the height cap compare like with like.
	h = scr(4);
	w = scr(3);
	scale = uiScaleFactor();
	if scale > 1
		w = w / scale;
		h = h / scale;
	end
end

function scale = uiScaleFactor()
% uiScaleFactor Ratio between uifigure units and physical screen pixels
%> On Linux the CEF windows follow the GTK display scale while
%> get(0,'ScreenSize') reports the physical pixel size. GDK_SCALE and the
%> Xft.dpi resource are what drive that scale: a 150 dpi desktop sizes every
%> window 1.5625x larger than its Position. Fall back to 1 (the historical
%> behaviour) when neither is set, which is also what Windows and macOS see
%> because they already report screen and figure units alike.
	scale = 1;
	if ~isunix || ismac
		return
	end
	gdkScale = str2double(getenv('GDK_SCALE'));
	if isfinite(gdkScale) && gdkScale > 1
		scale = gdkScale;
	end
	try
		[status, out] = system('xrdb -query');
		if status == 0
			tok = regexp(out, 'Xft\.dpi:\s*([0-9.]+)', 'tokens', 'once');
			if ~isempty(tok)
				dpi = str2double(tok{1});
				if isfinite(dpi) && dpi > 96
					scale = max(scale, dpi / 96);
				end
			end
		end
	catch
		%> leave scale untouched if xrdb is unavailable
	end
	scale = min(scale, 4);
end

function h = menuContentHeight(subH, widH, titleH, btnH, colOf, rowSpacing, padV)
% menuContentHeight Estimated pixel height of the menu for a column layout
	n = numel(widH);
	if all(colOf == 1)
		nRows = n + nnz(subH > 0) + (titleH > 0) + 1;
		h = 2*padV + titleH + sum(subH) + sum(widH) + btnH + ...
			rowSpacing * (nRows - 1);
		return
	end
	%> outer grid: title row, content row, button row
	h = 2*padV + titleH + btnH + 2*8;
	colH = zeros(1, 2);
	for c = 1:2
		idx = find(colOf == c);
		nRows = numel(idx) + nnz(subH(idx) > 0);
		colH(c) = sum(subH(idx)) + sum(widH(idx)) + ...
			rowSpacing * max(0, nRows - 1);
	end
	h = h + max(colH);
end

function colOf = splitColumns(blockH)
% splitColumns Assign the option groups to two balanced columns
%> Order is preserved: the first groups go in the left column, the rest in
%> the right one, split at the height that best balances the two.
	n = numel(blockH);
	cum = cumsum(blockH);
	[~, splitIdx] = min(abs(cum(1:n-1) - cum(end)/2));
	colOf = ones(1, n);
	colOf(splitIdx+1:end) = 2;
end

function h = estimateLabelHeight(txt, fontSize)
% estimateLabelHeight Pixel height of a label whose | become line breaks
	nLines = 1 + nnz(txt == '|');
	h = round(nLines * fontSize * 1.55) + 6;
end

function h = widgetRowHeight(info, Opt)
% widgetRowHeight Estimated pixel height of one option group's widget row
	switch info.type
		case 'textarea'
			nLines = 1 + nnz(info.textValue == newline);
			h = nLines * Opt.textLineHeight + 14;
			h = min(max(h, Opt.pixelHeigthUIcontrol + 6), 240);
		case 'listbox'
			h = numel(info.labels) * Opt.listRowHeight + 14;
			h = min(max(h, 80), 220);
		case 'slider'
			%> uislider draws its tick labels below the track, outside the
			%> component height, so the row needs room for both
			h = Opt.sliderRowHeight;
		case 'radio'
			h = numel(info.labels) * radioRowHeight(Opt) + 6;
		case 'checkbox'
			h = numel(info.labels) * (Opt.pixelHeigthUIcontrol - 6) + ...
				max(0, numel(info.labels) - 1) * 2 + 4;
		case 'pushbutton'
			h = numel(info.labels) * (Opt.pixelHeigthUIcontrol + 2) + ...
				max(0, numel(info.labels) - 1) * 4;
		otherwise
			h = Opt.pixelHeigthUIcontrol;
	end
	h = max(24, round(h));
end

function h = minimumWidgetHeight(info, Opt)
% minimumWidgetHeight Smallest sensible height a widget row may shrink to
	switch info.type
		case 'textarea'
			h = 2 * Opt.textLineHeight + 14;
		case 'listbox'
			h = max(3 * Opt.listRowHeight + 14, 60);
		otherwise
			h = widgetRowHeight(info, Opt);
	end
end

function info = classifyOption(optStr, numGroups, Opt)
% classifyOption Determine the type and contents of an option group
	info = struct('type', '', 'labels', {{}}, 'defaultIdx', [], ...
		'numericValue', [], 'textValue', '', 'isMultiline', false);

	if iscellstr(optStr) && (numGroups > 1)
		% Multi-group pushbutton → convert to popup or radio
		sep = repmat({'|'}, 1, length(optStr));
		sep{1} = sprintf('%s|', Opt.InsteadOfPushUse);
		joined = cat(1, sep, optStr);
		optStr = cat(2, joined{:});
		if strcmp(Opt.InsteadOfPushUse, 'r')
			info.type = 'radio';
		else
			info.type = 'popup';
		end
		[info.labels, info.defaultIdx] = parsePipeString(optStr);
		return;
	elseif iscellstr(optStr)
		info.type = 'pushbutton';
		info.labels = optStr;
		return;
	end

	if isnumeric(optStr)
		info.type = 'slider';
		sv = optStr;
		if length(sv) == 2
			sv(3) = sv(1) + 0.5 * diff(sv);
		elseif length(sv) == 3
			if sv(3) > sv(2) || sv(3) < sv(1)
				sv(3) = sv(1) + 0.5 * diff(sv);
			end
		else
			error('menuNN:slider:Bad numeric input length.')
		end
		if sv(1) > sv(2)
			error('menuNN:slider:Start value must be less than end value.');
		end
		info.numericValue = sv;
		return
	end

	if ischar(optStr) && length(optStr) >= 2
		prefix = optStr(1:2);
		switch prefix
			case 'r|'
				info.type = 'radio';
				[info.labels, info.defaultIdx] = parsePipeString(optStr(3:end));
			case 'p|'
				info.type = 'popup';
				[info.labels, info.defaultIdx] = parsePipeString(optStr(3:end));
			case 'x|'
				info.type = 'checkbox';
				[info.labels, info.defaultIdx] = parsePipeString(optStr(3:end));
			case 'l|'
				info.type = 'listbox';
				[info.labels, info.defaultIdx] = parsePipeString(optStr(3:end));
			case 't|'
				txt = optStr(3:end);
				% Strip ¤ markers
				txt(strfind(txt, '¤')) = [];
				if any(txt == '|')
					%> a pipe makes this a multiline text box
					info.type = 'textarea';
					info.textValue = strrep(txt, '|', newline);
					info.isMultiline = true;
				else
					%> a single line fits in a compact edit field
					info.type = 'textedit';
					info.textValue = txt;
					info.isMultiline = false;
				end
			otherwise
				error('menuNN:input:Unknown option prefix "%s".', prefix);
		end
	else
		error('menuNN:input:Unrecognised option format.');
	end
end

function [labels, defaultIdx] = parsePipeString(str)
% parsePipeString Split a pipe-separated string and find ¤ defaults
	markedIdx = strfind(str, '¤');
	pipeIdxOrig = strfind(str, '|');

	% Remove ¤ markers
	str(markedIdx) = [];

	% Split on | using the modified string
	pipeIdx = strfind(str, '|');

	if isempty(pipeIdx)
		labels = {str};
		defaultIdx = [];
		return;
	end

	numItems = length(pipeIdx) + 1;
	bounds = [0, pipeIdx, length(str) + 1];
	labels = cell(1, numItems);
	for k = 1:numItems
		labels{k} = str(bounds(k)+1 : bounds(k+1)-1);
	end

	% Find defaults using original positions (before ¤ removal)
	defaultIdx = [];
	for k = 1:length(markedIdx)
		pos = markedIdx(k);
		matchIdx = find(pos >= pipeIdxOrig, 1, 'last');
		if isempty(matchIdx)
			idx = 1;
		else
			idx = matchIdx + 1;
		end
		defaultIdx = [defaultIdx, idx]; %#ok<AGROW>
	end
	defaultIdx = unique(defaultIdx);
end

function sout = setdefaultsstruct(s, sdef)
% SETDEFAULTSSTRUCT Merge user struct with defaults
	sout = sdef;
	for f = fieldnames(s)'
		sout.(f{1}) = s.(f{1});
	end
end

function h = radioRowHeight(Opt)
% RADIOROWHEIGHT Pixel height of one row of radio buttons
%> The font size drives the height, with a little padding either side; the
%> value sizes the grid row and stacks the buttons inside the ButtonGroup,
%> so the two always agree.
	h = max(24, round(Opt.radiobuttonFontSize * 1.9) + 4);
end

function layoutRadios(bg, btns, rowH)
% LAYOUTRADIOS Stack radio buttons inside a ButtonGroup
%> ButtonGroup children live at pixel positions relative to the group and are
%> never arranged automatically, so stack them from the bottom up: the first
%> button ends up on top. The positions come from the row height, never from
%> bg.Position, because a container managed by a grid layout reports a stale
%> default size until it has been laid out, and positioning against that
%> default puts the buttons outside the group where they are clipped.
	w = max(50, bg.Position(3) - 2);
	n = numel(btns);
	for k = 1:n
		y = (n - k) * rowH + 2;
		btns{k}.Position = [1, y, w, rowH];
	end
end

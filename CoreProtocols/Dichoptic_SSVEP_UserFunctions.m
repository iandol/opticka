% ========================================================================
classdef Dichoptic_SSVEP_UserFunctions < userFunctions
%> @class Dichoptic_SSVEP_UserFunctions 
%> @brief Customised user functions for a Dichoptic SSVEP
%>  
%> This task needs customised drawing function as we need to draw stimuli
%> into left eye and right eye channels respectively...
%>
% ========================================================================

	%% ADD YOUR OWN VARIABLES (PROPERTIES) HERE ↓
	properties
		comment string = "Dichoptic SSVEP Task Functions"
	end

	methods

		%===================================================================
		% Class constructor (should be same name as class)
		function me = Dichoptic_SSVEP_UserFunctions()
		%===================================================================
			fprintf("===>>> Task starting: %s", me.comment);
		end

		%===================================================================
		function initialSetup(me)
		% Initial setup to run BEFORE the task starts
		% all child classes MUST add this method, 
		% even if it is empty
		% ===================================================================
			assert(me.sM.stereoMode > 0,"This task depends on a Stereo Mode");
		end

		% ===================================================================
		function shutdown(me)
		% After the task finishes
		% ===================================================================
			fprintf("===>>> Task ended: %s", me.comment);
		end

		%% ADD YOUR FUNCTIONS BELOW ↓

		% ===================================================================
		function myFixCross(me)
			me.sM.switchChannel(0);
			me.stims.draw(3);
			me.sM.switchChannel(1);
			me.stims.draw(3);
		end

		% ===================================================================
		function myDraw(me)
			me.sM.switchChannel(0);
			me.stims.draw(1);
			me.stims.draw(3);
			me.sM.switchChannel(1);
			me.stims.draw(2);
			me.stims.draw(3);
		end



	end

end
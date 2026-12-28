# gsrig: GSplus's core with a FujiNet, no window (gsrig.c). GSplus is taken
# from GSPLUS as it stands and patched in BUILD; the checkout is not touched.
GSPLUS ?= $(HOME)/Workspace/gsplus
BUILD ?= $(CURDIR)/../../build/gsrig

gsrig: $(BUILD)/GSplus

$(BUILD)/GSplus: gsrig.c patch.py
	mkdir -p $(BUILD)/src
	rsync -a --exclude .git $(GSPLUS)/ $(BUILD)/src/
	cp gsrig.c $(BUILD)/src/src/
	python3 patch.py $(BUILD)/src/src
	cmake -S $(BUILD)/src -B $(BUILD)/bld -DDRIVER=RIG -DCMAKE_BUILD_TYPE=Release \
	    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DCMAKE_C_FLAGS=-w -DCMAKE_CXX_FLAGS=-w > $(BUILD)/cmake.log
	$(MAKE) -C $(BUILD)/bld GSplus > $(BUILD)/make.log 2>&1 || { tail -30 $(BUILD)/make.log; false; }
	cp $$(find $(BUILD)/bld -name GSplus -type f) $@.new
	mv -f $@.new $@		# (one that runs keeps its own)

.PHONY: gsrig
